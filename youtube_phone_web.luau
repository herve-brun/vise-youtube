-- youtube_phone_web.luau — Pont Luau pour le plugin vise-youtube-web.asi.
--
-- Le plugin natif (.asi) hook D3D12 injecte les frames du helper WebView2
-- (ViseYouTubePlayer.exe, m.youtube.com) directement DANS la texture 512x1024
-- du téléphone du jeu. Ce script ne fait que :
--   1. enregistrer l'app « YouTube » sur l'écran d'accueil du téléphone ;
--   2. F9 : activer/désactiver l'injection vidéo ;
--   3. traduire clavier/manette en commandes envoyées au helper via vise.events.
--
-- Commandes (1 octet côté helper) : 0=fermer 1=ouvrir 2=haut 3=bas 4=gauche
-- 5=droite 6=valider 7=retour 8=plein écran.

local APP_ID = "vise_youtube_web"
local APP_LABEL = "YouTube"

local app_handle = nil
local app_registered = false
local enabled = false

local function emit_cmd(cmd)
    vise.events.emit("yt:cmd", { cmd = cmd })
end

local function pressed(name)
    local ok, v = pcall(vise.input.just_pressed, name)
    return ok and v == true
end

-- Navigation : clavier (flèches/Entrée/Échap) + manette si les noms sont supportés.
local NAV = {
    { keys = { "UP", "PAD_DPAD_UP" }, cmd = 2, label = "haut" },
    { keys = { "DOWN", "PAD_DPAD_DOWN" }, cmd = 3, label = "bas" },
    { keys = { "LEFT", "PAD_DPAD_LEFT" }, cmd = 4, label = "gauche" },
    { keys = { "RIGHT", "PAD_DPAD_RIGHT" }, cmd = 5, label = "droite" },
    { keys = { "RETURN", "PAD_A" }, cmd = 6, label = "valider" },
    { keys = { "BACK", "PAD_B" }, cmd = 7, label = "retour" },
    { keys = { "F10", "PAD_X" }, cmd = 8, label = "plein écran" },
}

vise.on_tick(function()
    if not vise.gameui.available() then
        return
    end

    if not app_registered then
        local ok, handle, err = pcall(vise.gameui.phone.app_add, APP_ID, APP_LABEL, nil, nil)
        if ok and handle ~= false then
            app_handle = handle
            app_registered = true
            vise.log("youtube_phone_web: app « " .. APP_LABEL .. " » enregistrée (handle=" .. tostring(handle) .. ")")
        else
            vise.log("youtube_phone_web: app indisponible (" .. tostring(err) .. ")")
        end
    end

    if app_registered and app_handle then
        local ok, sel = pcall(vise.gameui.phone.app_poll, app_handle)
        if ok and type(sel) == "number" and sel > 0 and not enabled then
            enabled = true
            emit_cmd(1)
            pcall(vise.gameui.notice, "toast", APP_LABEL, "Flux vidéo activé (F9 pour couper)")
            vise.log("youtube_phone_web: injection activée via l'app du téléphone")
        end
    end

    if pressed("F9") then
        enabled = not enabled
        emit_cmd(enabled and 1 or 0)
        vise.log("youtube_phone_web: injection " .. (enabled and "activée" or "désactivée"))
    end

    if enabled then
        for _, nav in ipairs(NAV) do
            for _, key in ipairs(nav.keys) do
                if pressed(key) then
                    emit_cmd(nav.cmd)
                    break
                end
            end
        end
    end
end)

vise.log("youtube_phone_web: chargé — F9 ou l'app « " .. APP_LABEL .. " » du téléphone pour lancer la vidéo")
