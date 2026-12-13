// ViseYouTubePlayer — helper WebView2 pour vise-youtube-web.asi.
//
// Rend m.youtube.com dans un WebView2 hors écran (fenêtre invisible,
// click-through, non activable), capture la page à ~15 FPS et stream les
// frames RGBA 512x1024 sur stdout pour le plugin VISE :
//   tag 1 + 512*1024*4 octets RGBA  = frame
//   tag 0                           = flux inactif (fermeture demandée)
//   tag 2                           = le joueur demande la sortie (ex: Échap)
// Commandes reçues sur stdin (1 octet) :
//   0 fermer, 1 ouvrir, 2 haut, 3 bas, 4 gauche, 5 droite, 6 valider,
//   7 retour, 8 plein écran — relayées à controller.js via WebMessage.

using System.Collections.Concurrent;
using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        if (args.Length != 1 || !int.TryParse(args[0], out int gamePid))
            return;
        Application.SetHighDpiMode(HighDpiMode.DpiUnaware);
        using var player = new PhonePlayer(gamePid, Console.OpenStandardOutput());
        Application.Run(player);
    }
}

internal sealed class PhonePlayer : Form
{
    private const int WidthPx = 512;
    private const int HeightPx = 1024;
    private const int RowBytes = WidthPx * 4;
    private const string Home = "https://m.youtube.com/";

    private readonly int gamePid;
    private readonly Process game;
    private readonly Stream pipe;
    private readonly WebView2 view = new() { Dock = DockStyle.Fill };
    private readonly System.Windows.Forms.Timer timer = new() { Interval = 66 };
    private readonly byte[] rgba = new byte[RowBytes * HeightPx];
    private readonly Bitmap frame = new(WidthPx, HeightPx, PixelFormat.Format32bppArgb);
    private readonly ConcurrentQueue<int> commands = new();
    private volatile bool requested;
    private bool active;
    private bool busy;
    private bool exitRequested;

    internal PhonePlayer(int gamePid, Stream pipe)
    {
        this.gamePid = gamePid;
        this.pipe = pipe;
        game = Process.GetProcessById(gamePid);
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        Rectangle desktop = SystemInformation.VirtualScreen;
        Location = new Point(desktop.Right + 32, desktop.Top);
        ClientSize = new Size(WidthPx - 20, HeightPx - 40);
        Controls.Add(view);
        Shown += InitializePlayer;
        timer.Tick += UpdatePlayer;
        _ = Task.Run(ReadCommands);
    }

    private void ReadCommands()
    {
        using Stream input = Console.OpenStandardInput();
        try
        {
            int command;
            while ((command = input.ReadByte()) >= 0)
            {
                if (command is 0 or 1)
                {
                    commands.Clear();
                    requested = command == 1;
                }
                else if (requested && command is >= 2 and <= 8)
                {
                    commands.Enqueue(command);
                }
            }
        }
        catch (IOException) { }
        requested = false;
    }

    protected override bool ShowWithoutActivation => true;

    protected override CreateParams CreateParams
    {
        get
        {
            var options = base.CreateParams;
            options.ExStyle |= 0x080000a0; // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT
            return options;
        }
    }

    private async void InitializePlayer(object? sender, EventArgs args)
    {
        try
        {
            string profile = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "VISE", "YouTubePhone", "WebView2");
            var environment = await CoreWebView2Environment.CreateAsync(userDataFolder: profile);
            await view.EnsureCoreWebView2Async(environment);
            CoreWebView2 browser = view.CoreWebView2;
            browser.Settings.AreDevToolsEnabled = false;
            browser.Settings.AreDefaultContextMenusEnabled = false;
            browser.Settings.AreHostObjectsAllowed = false;
            browser.Settings.IsWebMessageEnabled = true;
            browser.NewWindowRequested += (_, e) => e.Handled = true;
            browser.DownloadStarting += (_, e) => e.Cancel = true;
            browser.IsMuted = true;
            browser.WebMessageReceived += HandleController;
            browser.NavigationStarting += (_, e) =>
            {
                e.Cancel = !IsYouTube(e.Uri);
            };
            string chrome = browser.Settings.UserAgent.Split(' ')
                .FirstOrDefault(p => p.StartsWith("Chrome/", StringComparison.Ordinal))
                ?? "Chrome/130.0.0.0";
            browser.Settings.UserAgent =
                $"Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) {chrome} Mobile Safari/537.36";
            string controller = await File.ReadAllTextAsync(
                Path.Combine(AppContext.BaseDirectory, "web", "controller.js"));
            await browser.AddScriptToExecuteOnDocumentCreatedAsync(controller);
            browser.NavigationCompleted += (_, e) =>
            {
                if (e.IsSuccess) timer.Start();
            };
            browser.Navigate(Home);
        }
        catch (Exception error)
        {
            Console.Error.WriteLine($"ViseYouTubePlayer: {error.Message}");
            Close();
        }
    }

    private async void UpdatePlayer(object? sender, EventArgs args)
    {
        if (game.HasExited)
        {
            Close();
            return;
        }
        if (busy || view.CoreWebView2 is not { } browser)
            return;
        busy = true;
        try
        {
            GetWindowThreadProcessId(GetForegroundWindow(), out uint foreground);
            if (requested != active)
            {
                active = requested;
                browser.PostWebMessageAsJson(active ? """{"kind":"open"}""" : """{"kind":"close"}""");
                if (!active)
                {
                    exitRequested = false;
                    pipe.WriteByte(0);
                    pipe.Flush();
                }
            }
            browser.IsMuted = !active || foreground != gamePid;
            if (!active)
                return;

            while (commands.TryDequeue(out int command))
            {
                if (command == 8)
                {
                    await browser.ExecuteScriptAsync(
                        "window.viseYtToggleFullscreen?.() ?? false");
                }
                else
                {
                    browser.PostWebMessageAsJson(JsonSerializer.Serialize(new { kind = "pad", command }));
                }
            }

            if (exitRequested)
            {
                exitRequested = false;
                pipe.WriteByte(2);
                pipe.Flush();
                return;
            }

            using var preview = new MemoryStream();
            await browser.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, preview);
            preview.Position = 0;
            using (var image = Image.FromStream(preview))
            using (Graphics g = Graphics.FromImage(frame))
            {
                g.Clear(Color.FromArgb(20, 20, 20));
                g.DrawImage(image, new Rectangle(10, 20, WidthPx - 20, HeightPx - 40));
            }

            var locked = frame.LockBits(new Rectangle(0, 0, WidthPx, HeightPx),
                ImageLockMode.ReadOnly, frame.PixelFormat);
            try
            {
                for (int row = 0; row < HeightPx; row++)
                    Marshal.Copy(locked.Scan0 + row * locked.Stride, rgba, row * RowBytes, RowBytes);
            }
            finally
            {
                frame.UnlockBits(locked);
            }

            for (int i = 0; i < rgba.Length; i += 4)
                (rgba[i], rgba[i + 2]) = (rgba[i + 2], rgba[i]);
            pipe.WriteByte(1);
            await pipe.WriteAsync(rgba);
            await pipe.FlushAsync();
        }
        catch (IOException) { Close(); }
        catch (Exception error)
        {
            Console.Error.WriteLine($"ViseYouTubePlayer: {error.Message}");
        }
        finally
        {
            busy = false;
        }
    }

    private static bool IsYouTube(string address)
    {
        return Uri.TryCreate(address, UriKind.Absolute, out var url)
            && url.Scheme == Uri.UriSchemeHttps
            && url.IsDefaultPort
            && url.Host is "m.youtube.com" or "www.youtube.com" or "consent.youtube.com";
    }

    private void HandleController(object? sender, CoreWebView2WebMessageReceivedEventArgs args)
    {
        if (!active || !IsYouTube(args.Source) || sender is not CoreWebView2 browser)
            return;
        try
        {
            using var message = JsonDocument.Parse(args.WebMessageAsJson);
            var body = message.RootElement;
            if (body.ValueKind != JsonValueKind.Object)
                return;
            if (body.TryGetProperty("exit", out var exit) && exit.ValueKind == JsonValueKind.True)
            {
                exitRequested = true;
                return;
            }
            if (body.TryGetProperty("back", out var back) && back.ValueKind == JsonValueKind.True)
            {
                if (browser.CanGoBack) browser.GoBack();
                else exitRequested = true;
            }
        }
        catch (Exception error) when (error is JsonException or InvalidOperationException or COMException)
        {
            Console.Error.WriteLine($"ViseYouTubePlayer controller: {error.Message}");
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            timer.Dispose();
            frame.Dispose();
            game.Dispose();
            pipe.Dispose();
        }
        base.Dispose(disposing);
    }

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint processId);
}
