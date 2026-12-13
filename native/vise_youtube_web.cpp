// vise-youtube-web.asi — Plugin VISE (C++20, Windows x64) qui injecte les frames
// d'un helper WebView2 (ViseYouTubePlayer.exe, m.youtube.com) DANS la texture
// 512x1024 du téléphone de GTA VI, via des hooks de vtable D3D12.
//
// Mécanisme (empreinte identique à celle observée sur le build 1.0.2.1) :
//   - ID3D12Device::CreateRenderTargetView  (vtable[20]) : toute texture 2D
//     512x1024 RGBA8 avec ALLOW_RENDER_TARGET devient un candidat « écran téléphone ».
//   - ID3D12GraphicsCommandList7::Barrier  (vtable[80]) : à la transition
//     RENDER_TARGET -> SHADER_RESOURCE de cette texture, on injecte un
//     CopyTextureRegion upload -> téléphone, enveloppé de barriers synthétiques.
//   - ID3D12CommandQueue::ExecuteCommandLists (vtable[10]) + fence, et
//     ID3D12GraphicsCommandList::Reset (vtable[10]) : maintien en vie des buffers
//     upload jusqu'à exécution GPU.
//   Les indices de vtable suivent la disposition observée du d3d12.dll de GTA VI ;
//   à re-vérifier dans d3d12.h du Windows SDK si le jeu est mis à jour.
//
// Entrées : événements VISE "yt:cmd" {"cmd":N} émis par youtube_phone_web.luau,
//           N = 1 octet de commande relayé vers le stdin du helper.
// Sorties : frames RGBA 512x1024 lues sur le stdout du helper (tag 1 + pixels).

#include <windows.h>
#include <d3d12.h>

#include <atomic>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include <vise.h>
#include <vise.hpp>

#pragma comment(lib, "d3d12.lib")

namespace {

constexpr UINT PHONE_W = 512;
constexpr UINT PHONE_H = 1024;
constexpr UINT PHONE_PITCH = PHONE_W * 4;
constexpr SIZE_T FRAME_BYTES = SIZE_T(PHONE_PITCH) * PHONE_H;

// Indices de vtable (disposition observée sur GTA VI 1.0.2.1, cf. PocketDroid).
constexpr int VT_DEVICE_CreateRenderTargetView = 20;
constexpr int VT_QUEUE_ExecuteCommandLists = 10;
constexpr int VT_LIST_Reset = 10;
constexpr int VT_LIST7_Barrier = 80;

using RTVFn = void(STDMETHODCALLTYPE*)(ID3D12Device*, ID3D12Resource*, const D3D12_RENDER_TARGET_VIEW_DESC*, D3D12_CPU_DESCRIPTOR_HANDLE);
using BarrierFn = void(STDMETHODCALLTYPE*)(ID3D12GraphicsCommandList7*, UINT, const D3D12_BARRIER_GROUP*);
using ExecuteFn = void(STDMETHODCALLTYPE*)(ID3D12CommandQueue*, UINT, ID3D12CommandList* const*);
using ResetFn = HRESULT(STDMETHODCALLTYPE*)(ID3D12GraphicsCommandList*, ID3D12CommandAllocator*, ID3D12PipelineState*);

RTVFn origRTV = nullptr;
BarrierFn origBarrier = nullptr;
ExecuteFn origExecute = nullptr;
ResetFn origReset = nullptr;

std::atomic<bool> g_ready{false};
std::atomic<bool> g_enabled{false};
std::mutex g_mu;
std::vector<ID3D12Resource*> g_candidates;

// Dernière frame reçue du helper + double buffer.
std::mutex g_frameMu;
std::vector<unsigned char> g_frameA, g_frameB;
bool g_hasFrameA = false;
std::vector<unsigned char>* g_front = &g_frameA;
std::vector<unsigned char>* g_back = &g_frameB;

// Buffers upload en vol (attendent le fence GPU).
struct Pending {
    ID3D12Fence* fence;
    UINT64 value;
    std::vector<IUnknown*> refs;
};
std::mutex g_pendingMu;
std::vector<Pending> g_pending;

DWORD WINAPI frame_reader_main(void*);

// Processus helper.
HANDLE g_helperStdin = nullptr;
HANDLE g_helperStdout = nullptr;
PROCESS_INFORMATION g_helperPI{};
std::atomic<bool> g_helperRunning{false};

void log_line(const char* msg)
{
    if (FILE* f = fopen("vise-youtube-web.log", "a")) {
        fprintf(f, "[vise-youtube-web] %s\n", msg);
        fclose(f);
    }
}

bool patch_vtable(void* obj, int index, void* detour, void** original)
{
    void** vt = *reinterpret_cast<void***>(obj);
    DWORD oldProtect = 0;
    if (!VirtualProtect(&vt[index], sizeof(void*), PAGE_EXECUTE_READWRITE, &oldProtect))
        return false;
    *original = vt[index];
    vt[index] = detour;
    VirtualProtect(&vt[index], sizeof(void*), oldProtect, &oldProtect);
    return true;
}

void unpatch_vtable(void* obj, int index, void* original)
{
    void** vt = *reinterpret_cast<void***>(obj);
    DWORD oldProtect = 0;
    if (VirtualProtect(&vt[index], sizeof(void*), PAGE_EXECUTE_READWRITE, &oldProtect)) {
        vt[index] = original;
        VirtualProtect(&vt[index], sizeof(void*), oldProtect, &oldProtect);
    }
}

bool is_phone_candidate(ID3D12Resource* r)
{
    if (!r) return false;
    D3D12_RESOURCE_DESC d = r->GetDesc();
    return d.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE2D
        && d.Width == PHONE_W && d.Height == PHONE_H
        && d.DepthOrArraySize == 1 && d.MipLevels == 1 && d.SampleDesc.Count == 1
        && (d.Format == DXGI_FORMAT_R8G8B8A8_UNORM
            || d.Format == DXGI_FORMAT_R8G8B8A8_UNORM_SRGB
            || d.Format == DXGI_FORMAT_R8G8B8A8_TYPELESS)
        && (d.Flags & D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET);
}

void STDMETHODCALLTYPE hookRTV(ID3D12Device* dev, ID3D12Resource* r, const D3D12_RENDER_TARGET_VIEW_DESC* v, D3D12_CPU_DESCRIPTOR_HANDLE h)
{
    if (r && is_phone_candidate(r)) {
        std::lock_guard<std::mutex> l(g_mu);
        bool known = false;
        for (auto* c : g_candidates) if (c == r) { known = true; break; }
        if (!known) {
            r->AddRef();
            g_candidates.push_back(r);
            log_line("écran téléphone détecté (512x1024 RT)");
        }
    }
    origRTV(dev, r, v, h);
}

bool whole_texture(const D3D12_BARRIER_SUBRESOURCE_RANGE& s)
{
    return s.IndexOrFirstMipLevel == 0xFFFFFFFFu
        || (s.IndexOrFirstMipLevel == 0 && (s.NumMipLevels == 0 || s.NumMipLevels == 1)
            && s.FirstArraySlice == 0 && (s.NumArraySlices == 0 || s.NumArraySlices == 1)
            && s.FirstPlane == 0 && (s.NumPlanes == 0 || s.NumPlanes == 1));
}

// Remplit un buffer upload avec la dernière frame et l'injecte dans la cible.
bool inject_frame(ID3D12GraphicsCommandList7* list, ID3D12Resource* target)
{
    std::vector<unsigned char> frame;
    {
        std::lock_guard<std::mutex> l(g_frameMu);
        if (g_front->empty()) return false;
        frame = *g_front;
    }

    ID3D12Device* dev = nullptr;
    if (FAILED(target->GetDevice(IID_PPV_ARGS(&dev))) || !dev)
        return false;

    D3D12_HEAP_PROPERTIES heap{};
    heap.Type = D3D12_HEAP_TYPE_UPLOAD;
    heap.CreationNodeMask = heap.VisibleNodeMask = 1;
    D3D12_RESOURCE_DESC bd{};
    bd.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER;
    bd.Width = FRAME_BYTES;
    bd.Height = 1;
    bd.DepthOrArraySize = 1;
    bd.MipLevels = 1;
    bd.SampleDesc = {1, 0};
    bd.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR;

    ID3D12Resource* upload = nullptr;
    if (FAILED(dev->CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &bd,
            D3D12_RESOURCE_STATE_GENERIC_READ, nullptr, IID_PPV_ARGS(&upload))))
        return false;

    void* mapped = nullptr;
    D3D12_RANGE noRead{0, 0};
    if (FAILED(upload->Map(0, &noRead, &mapped))) {
        upload->Release();
        return false;
    }
    memcpy(mapped, frame.data(), FRAME_BYTES);
    D3D12_RANGE written{0, FRAME_BYTES};
    upload->Unmap(0, &written);

    D3D12_TEXTURE_BARRIER t{};
    t.pResource = target;
    t.Subresources = {0xFFFFFFFFu, 0, 0, 0, 0};
    t.SyncBefore = D3D12_BARRIER_SYNC_RENDER_TARGET;
    t.SyncAfter = D3D12_BARRIER_SYNC_COPY;
    t.AccessBefore = D3D12_BARRIER_ACCESS_RENDER_TARGET;
    t.AccessAfter = D3D12_BARRIER_ACCESS_COPY_DEST;
    t.LayoutBefore = D3D12_BARRIER_LAYOUT_RENDER_TARGET;
    t.LayoutAfter = D3D12_BARRIER_LAYOUT_COPY_DEST;
    D3D12_BARRIER_GROUP one{};
    one.Type = D3D12_BARRIER_TYPE_TEXTURE;
    one.NumBarriers = 1;
    one.pTextureBarriers = &t;
    origBarrier(list, 1, &one);

    D3D12_TEXTURE_COPY_LOCATION from{}, to{};
    from.pResource = upload;
    from.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
    from.PlacedFootprint = {0, {DXGI_FORMAT_R8G8B8A8_UNORM, PHONE_W, PHONE_H, 1, PHONE_PITCH}};
    to.pResource = target;
    to.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
    to.SubresourceIndex = 0;
    list->CopyTextureRegion(&to, 0, 0, 0, &from, nullptr);

    t.SyncBefore = D3D12_BARRIER_SYNC_COPY;
    t.SyncAfter = D3D12_BARRIER_SYNC_RENDER_TARGET;
    t.AccessBefore = D3D12_BARRIER_ACCESS_COPY_DEST;
    t.AccessAfter = D3D12_BARRIER_ACCESS_RENDER_TARGET;
    t.LayoutBefore = D3D12_BARRIER_LAYOUT_COPY_DEST;
    t.LayoutAfter = D3D12_BARRIER_LAYOUT_RENDER_TARGET;
    origBarrier(list, 1, &one);

    upload->AddRef();
    target->AddRef();
    {
        std::lock_guard<std::mutex> l(g_pendingMu);
        Pending p{};
        p.refs = {upload, target};
        g_pending.push_back(p);
    }
    dev->Release();
    return true;
}

void STDMETHODCALLTYPE hookBarrier(ID3D12GraphicsCommandList7* list, UINT count, const D3D12_BARRIER_GROUP* groups)
{
    origBarrier(list, count, groups);
    if (!g_ready.load() || !g_enabled.load() || !groups)
        return;
    if (list->GetType() != D3D12_COMMAND_LIST_TYPE_DIRECT)
        return;

    std::lock_guard<std::mutex> l(g_mu);
    for (UINT i = 0; i < count && g_candidates.size() == 1; ++i) {
        const D3D12_BARRIER_GROUP& g = groups[i];
        if (g.Type != D3D12_BARRIER_TYPE_TEXTURE || !g.pTextureBarriers)
            continue;
        for (UINT j = 0; j < g.NumBarriers; ++j) {
            const D3D12_TEXTURE_BARRIER& b = g.pTextureBarriers[j];
            bool isCandidate = false;
            for (auto* c : g_candidates) if (c == b.pResource) { isCandidate = true; break; }
            if (!isCandidate)
                continue;
            if (b.LayoutBefore == D3D12_BARRIER_LAYOUT_RENDER_TARGET
                && (b.AccessBefore & D3D12_BARRIER_ACCESS_RENDER_TARGET)
                && (b.AccessAfter & D3D12_BARRIER_ACCESS_SHADER_RESOURCE)
                && b.Flags == D3D12_TEXTURE_BARRIER_FLAG_NONE
                && whole_texture(b.Subresources)) {
                inject_frame(list, b.pResource);
            }
        }
    }
}

void STDMETHODCALLTYPE hookExecute(ID3D12CommandQueue* q, UINT n, ID3D12CommandList* const* lists)
{
    // Fence pour savoir quand les buffers upload injectés sont consommés.
    if (g_ready.load()) {
        std::lock_guard<std::mutex> l(g_pendingMu);
        if (!g_pending.empty()) {
            ID3D12Device* dev = nullptr;
            ID3D12Fence* fence = nullptr;
            if (SUCCEEDED(q->GetDevice(IID_PPV_ARGS(&dev))) && dev
                && SUCCEEDED(dev->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&fence))) && fence) {
                UINT64 v = 1;
                for (auto& p : g_pending) { p.fence = fence; p.value = ++v; }
                for (auto& p : g_pending)
                    q->Signal(fence, p.value);
                fence->Release();
            }
            if (dev) dev->Release();
        }
    }
    origExecute(q, n, lists);
}

HRESULT STDMETHODCALLTYPE hookReset(ID3D12GraphicsCommandList* list, ID3D12CommandAllocator* a, ID3D12PipelineState* p)
{
    return origReset(list, a, p);
}

// Libère les buffers upload dont le fence est atteint (appelé depuis le thread lecteur).
void collect_pending()
{
    std::lock_guard<std::mutex> l(g_pendingMu);
    for (auto it = g_pending.begin(); it != g_pending.end();) {
        if (it->fence && it->fence->GetCompletedValue() >= it->value) {
            for (auto* r : it->refs) r->Release();
            if (it->fence) it->fence->Release();
            it = g_pending.erase(it);
        } else {
            ++it;
        }
    }
}

// Thread de lecture des frames du helper : tag(1 octet) + payload.
// tag 1 = frame RGBA (FRAME_BYTES), 0 = flux inactif, 2 = le helper demande la sortie.
void reader_thread(HANDLE stdoutPipe)
{
    unsigned char tag = 0;
    while (g_helperRunning.load()) {
        DWORD got = 0;
        if (!ReadFile(stdoutPipe, &tag, 1, &got, nullptr) || got != 1)
            break;
        if (tag == 1) {
            std::vector<unsigned char> buf(FRAME_BYTES);
            unsigned char* p = buf.data();
            SIZE_T remaining = FRAME_BYTES;
            while (remaining > 0) {
                DWORD chunk = 0;
                if (!ReadFile(stdoutPipe, p, DWORD(remaining > 1 << 20 ? 1 << 20 : remaining), &chunk, nullptr) || chunk == 0)
                    break;
                p += chunk;
                remaining -= chunk;
            }
            if (remaining == 0) {
                std::lock_guard<std::mutex> l(g_frameMu);
                *g_back = std::move(buf);
                std::swap(g_front, g_back);
            }
        } else if (tag == 2) {
            g_enabled.store(false);
        }
        collect_pending();
    }
}

void send_command(unsigned char cmd)
{
    if (!g_helperStdin) return;
    DWORD written = 0;
    WriteFile(g_helperStdin, &cmd, 1, &written, nullptr);
}

bool spawn_helper()
{
    HMODULE self = nullptr;
    if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            reinterpret_cast<LPCSTR>(&spawn_helper), &self))
        return false;
    char path[MAX_PATH];
    if (!GetModuleFileNameA(self, path, MAX_PATH))
        return false;
    std::string dir = path;
    size_t slash = dir.find_last_of("\\/");
    if (slash != std::string::npos) dir.resize(slash + 1);
    std::string exe = dir + "ViseYouTubePlayer\\ViseYouTubePlayer.exe";

    SECURITY_ATTRIBUTES sa{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
    HANDLE outR = nullptr, outW = nullptr, inR = nullptr, inW = nullptr;
    if (!CreatePipe(&outR, &outW, &sa, 0) || !CreatePipe(&inR, &inW, &sa, 0))
        return false;
    SetHandleInformation(outR, HANDLE_FLAG_INHERIT, 0);
    SetHandleInformation(inW, HANDLE_FLAG_INHERIT, 0);

    STARTUPINFOA si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = inR;
    si.hStdOutput = outW;
    si.hStdError = outW;

    std::string cmdline = "\"" + exe + "\" " + std::to_string(GetCurrentProcessId());
    std::vector<char> cmd(cmdline.begin(), cmdline.end());
    cmd.push_back('\0');

    if (!CreateProcessA(nullptr, cmd.data(), nullptr, nullptr, TRUE,
            CREATE_NO_WINDOW, nullptr, nullptr, &si, &g_helperPI)) {
        CloseHandle(outR); CloseHandle(outW); CloseHandle(inR); CloseHandle(inW);
        return false;
    }
    CloseHandle(outW); CloseHandle(inR);
    g_helperStdin = inW;
    g_helperStdout = outR;
    g_helperRunning.store(true);
    CreateThread(nullptr, 0, &frame_reader_main, nullptr, 0, nullptr);
    log_line("helper WebView2 démarré");
    return true;
}

// --- Pont événements VISE ---

const vise_host_api_v1* g_host = nullptr;
vise_handle_t g_tick{};
vise_handle_t g_cmdSub{};

DWORD WINAPI frame_reader_main(void*)
{
    reader_thread(g_helperStdout);
    return 0;
}

void VISE_CALL on_cmd_event(void*, vise_str_view_t name, vise_str_view_t payload)
{
    if (name.len != 6 || strncmp(name.data, "yt:cmd", 6) != 0)
        return;
    // payload JSON minimal : {"cmd":N}
    const char* p = payload.len ? payload.data : "";
    const char* k = strstr(p, "\"cmd\"");
    if (!k) return;
    int cmd = 0;
    if (sscanf_s(k, "\"cmd\"%*[: ]%d", &cmd) == 1 && cmd >= 0 && cmd <= 255)
        send_command((unsigned char)cmd);
}

void VISE_CALL on_tick(void*, double)
{
    collect_pending();
}

bool install_d3d12_hooks()
{
    ID3D12Device* dev = nullptr;
    if (FAILED(D3D12CreateDevice(nullptr, D3D_FEATURE_LEVEL_12_0, IID_PPV_ARGS(&dev))) || !dev)
        return false;
    ID3D12CommandAllocator* alloc = nullptr;
    ID3D12GraphicsCommandList* list = nullptr;
    ID3D12GraphicsCommandList7* list7 = nullptr;
    ID3D12CommandQueue* queue = nullptr;
    D3D12_COMMAND_QUEUE_DESC qd{};
    qd.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
    bool ok = SUCCEEDED(dev->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&alloc)))
        && SUCCEEDED(dev->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc, nullptr, IID_PPV_ARGS(&list)))
        && SUCCEEDED(list->QueryInterface(IID_PPV_ARGS(&list7)))
        && SUCCEEDED(dev->CreateCommandQueue(&qd, IID_PPV_ARGS(&queue)));
    if (ok) {
        ok = patch_vtable(dev, VT_DEVICE_CreateRenderTargetView, reinterpret_cast<void*>(&hookRTV), reinterpret_cast<void**>(&origRTV))
            && patch_vtable(queue, VT_QUEUE_ExecuteCommandLists, reinterpret_cast<void*>(&hookExecute), reinterpret_cast<void**>(&origExecute))
            && patch_vtable(list, VT_LIST_Reset, reinterpret_cast<void*>(&hookReset), reinterpret_cast<void**>(&origReset))
            && patch_vtable(list7, VT_LIST7_Barrier, reinterpret_cast<void*>(&hookBarrier), reinterpret_cast<void**>(&origBarrier));
    }
    if (list7) list7->Release();
    if (list) list->Release();
    if (alloc) alloc->Release();
    if (queue) queue->Release();
    dev->Release();
    if (ok) {
        g_ready.store(true);
        log_line("hooks D3D12 actifs");
    } else {
        log_line("échec de l'installation des hooks D3D12");
    }
    return ok;
}

void remove_d3d12_hooks()
{
    g_ready.store(false);
    // Les vtables sont relues depuis une instance fraîche (mêmes adresses de classe).
    ID3D12Device* dev = nullptr;
    if (SUCCEEDED(D3D12CreateDevice(nullptr, D3D_FEATURE_LEVEL_12_0, IID_PPV_ARGS(&dev))) && dev) {
        ID3D12CommandAllocator* alloc = nullptr;
        ID3D12GraphicsCommandList* list = nullptr;
        ID3D12GraphicsCommandList7* list7 = nullptr;
        ID3D12CommandQueue* queue = nullptr;
        D3D12_COMMAND_QUEUE_DESC qd{};
        qd.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
        if (SUCCEEDED(dev->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&alloc)))
            && SUCCEEDED(dev->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc, nullptr, IID_PPV_ARGS(&list)))
            && SUCCEEDED(list->QueryInterface(IID_PPV_ARGS(&list7)))
            && SUCCEEDED(dev->CreateCommandQueue(&qd, IID_PPV_ARGS(&queue)))) {
            if (origRTV) unpatch_vtable(dev, VT_DEVICE_CreateRenderTargetView, reinterpret_cast<void*>(origRTV));
            if (origExecute) unpatch_vtable(queue, VT_QUEUE_ExecuteCommandLists, reinterpret_cast<void*>(origExecute));
            if (origReset) unpatch_vtable(list, VT_LIST_Reset, reinterpret_cast<void*>(origReset));
            if (origBarrier) unpatch_vtable(list7, VT_LIST7_Barrier, reinterpret_cast<void*>(origBarrier));
        }
        if (list7) list7->Release();
        if (list) list->Release();
        if (alloc) alloc->Release();
        if (queue) queue->Release();
        dev->Release();
    }
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    if (!vise_host_compatible(host))
        return VISE_ERR_ABI_MISMATCH;
    if (!info || !host->log || !host->register_tick || !host->subscribe_event)
        return VISE_ERR_INVALID_ARG;

    int hasTick = 0, hasEvents = 0;
    host->query_capability(host->ctx, vise::view("script_tick"), &hasTick);
    host->query_capability(host->ctx, vise::view("events"), &hasEvents);
    if (!hasTick || !hasEvents)
        return VISE_ERR_NOT_SUPPORTED;

    if (host->register_tick(host->ctx, &on_tick, nullptr, &g_tick) != VISE_OK)
        return VISE_ERR_INTERNAL;
    if (host->subscribe_event(host->ctx, vise::view("yt:cmd"), &on_cmd_event, nullptr, &g_cmdSub) != VISE_OK)
        return VISE_ERR_INTERNAL;

    vise_status_t status = vise::fill_info(info, "vise-youtube-web", "0.1.0", "herve-brun");
    if (status != VISE_OK)
        return status;

    g_host = host;
    g_frameA.resize(FRAME_BYTES);
    g_frameB.resize(FRAME_BYTES);
    install_d3d12_hooks();
    spawn_helper();
    host->log(host->ctx, VISE_LOG_INFO, vise::view("vise-youtube-web loaded"));
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host)
{
    if (g_host != host)
        return;
    g_enabled.store(false);
    if (host->unsubscribe_event)
        host->unsubscribe_event(host->ctx, g_cmdSub);
    if (host->unregister_tick)
        host->unregister_tick(host->ctx, g_tick);
    g_helperRunning.store(false);
    if (g_helperStdin) { send_command(0); CloseHandle(g_helperStdin); g_helperStdin = nullptr; }
    if (g_helperPI.hProcess) {
        WaitForSingleObject(g_helperPI.hProcess, 2000);
        TerminateProcess(g_helperPI.hProcess, 0);
        CloseHandle(g_helperPI.hProcess);
        CloseHandle(g_helperPI.hThread);
    }
    if (g_helperStdout) { CloseHandle(g_helperStdout); g_helperStdout = nullptr; }
    remove_d3d12_hooks();
    g_host = nullptr;
}
