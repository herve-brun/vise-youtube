-- youtube_phone.luau — Mod VISE : affiche YouTube sur le téléphone du personnage (GTA VI, build 1.0.2.1).
--
-- Installation : copier ce fichier dans le dossier `scripts/` de VISE (hot-reload automatique).
-- Utilisation   : ouvrir le téléphone du personnage et lancer l'app « YouTube »,
--                 ou appuyer sur F9 pour forcer l'affichage à l'écran.
-- Vignettes     : placer des images optionnelles dans `scripts/youtube_assets/thumb1.png`, `thumb2.png`, ...

local APP_ID = "vise_youtube"
local APP_LABEL = "YouTube"
local TOGGLE_KEY = "F9"

local HUD_W = 1920.0
local HUD_H = 1080.0

local VIDEOS = {
    { title = "GTA VI — Bande-annonce officielle", channel = "Rockstar Games", views = "12 M de vues", duration = "2:31", tint = { 0.60, 0.10, 0.10 } },
    { title = "Leonida en 4K : la ville de Vice City", channel = "ViceClips", views = "842 K de vues", duration = "8:14", tint = { 0.10, 0.35, 0.55 } },
    { title = "Top 10 des voitures de sport", channel = "AutoMag", views = "3,1 M de vues", duration = "12:05", tint = { 0.15, 0.45, 0.20 } },
    { title = "Tutoriel : survie en mode hardcore", channel = "ProGamerFR", views = "156 K de vues", duration = "21:47", tint = { 0.45, 0.30, 0.10 } },
    { title = "Compilation de fails GTA VI", channel = "Rire & Jeux", views = "5,7 M de vues", duration = "10:02", tint = { 0.50, 0.15, 0.45 } },
}

local app_handle = nil
local app_registered = false

local phone_open = false
local screen_rect = nil -- { x, y, w, h } normalisé 0..1

local force_overlay = false
local mode = "off" -- "off" | "browse" | "watch"
local watching = 0
local progress = 0.0

local page_handle = nil

local function log(msg)
    vise.log("youtube_phone: " .. msg)
end

local function close_page()
    if page_handle then
        pcall(vise.gameui.page_close, page_handle)
        page_handle = nil
    end
end

local function open_browse_page()
    if not vise.gameui.available() then
        return
    end
    close_page()
    local buttons = {}
    for i, v in ipairs(VIDEOS) do
        buttons[i] = "▶ " .. v.title
    end
    buttons[#buttons + 1] = "Fermer"
    local body = "Bienvenue sur YouTube.\nSélectionne une vidéo :"
    for i, v in ipairs(VIDEOS) do
        body = body .. string.format("\n%d. %s — %s (%s)", i, v.title, v.channel, v.views)
    end
    local handle, err = vise.gameui.page(APP_LABEL, body, buttons, 5)
    if type(handle) == "string" or type(handle) == "number" then
        page_handle = handle
        mode = "browse"
        log("page de navigation ouverte")
    else
        log("page indisponible (" .. tostring(err) .. ")")
    end
end

local function start_watch(index)
    watching = index
    progress = 0.0
    mode = "watch"
    close_page()
    local v = VIDEOS[index]
    if v then
        pcall(vise.gameui.notice, "toast", APP_LABEL, "Lecture : " .. v.title)
        vise.storage.set("last_video", index)
        log("lecture de la vidéo #" .. index)
    end
end

vise.on_tick(function(dt)
    dt = dt or 0.0

    if not vise.gameui.available() then
        return
    end

    if not app_registered then
        local ok, handle, err = pcall(vise.gameui.phone.app_add, APP_ID, APP_LABEL, nil, nil)
        if ok and (type(handle) == "number" or type(handle) == "boolean") and handle ~= false then
            app_handle = handle
            app_registered = true
            log("app « " .. APP_LABEL .. " » enregistrée sur le téléphone (handle=" .. tostring(handle) .. ")")
        else
            log("enregistrement de l'app impossible (" .. tostring(err) .. ")")
        end
    end

    if vise.input.just_pressed(TOGGLE_KEY) then
        force_overlay = not force_overlay
        if not force_overlay and mode ~= "off" then
            mode = "off"
            close_page()
        end
        log("overlay forcé: " .. tostring(force_overlay))
    end

    phone_open = vise.gameui.phone.is_open()
    if phone_open then
        local x, y, w, h = vise.gameui.phone.screen_rect()
        if x and y and w and h then
            screen_rect = { x = x, y = y, w = w, h = h }
        end
    end

    if app_registered and app_handle then
        local ok, sel = pcall(vise.gameui.phone.app_poll, app_handle)
        if ok and type(sel) == "number" and sel > 0 then
            open_browse_page()
        end
    end

    if page_handle and mode == "browse" then
        local ok, pressed = pcall(vise.gameui.page_poll, page_handle)
        if ok and type(pressed) == "number" and pressed > 0 then
            if pressed <= #VIDEOS then
                start_watch(pressed)
            else
                mode = "off"
                close_page()
            end
        end
    end

    if mode == "watch" then
        progress = progress + dt
        local v = VIDEOS[watching]
        if v then
            -- Durée fictive de 30 s par vidéo pour la démo.
            if progress >= 30.0 then
                mode = "off"
                watching = 0
                pcall(vise.gameui.notice, "toast", APP_LABEL, "Fin de la lecture")
                log("fin de la lecture")
            end
        end
    end
end)

local function draw_phone_panel(px, py, pw, ph)
    -- Fond de l'écran du téléphone.
    vise.ui.draw_rect(px, py, pw, ph, 0.05, 0.05, 0.06, 0.98, 24.0)

    -- Barre d'en-tête rouge façon YouTube.
    local header_h = ph * 0.10
    vise.ui.draw_rect(px, py, pw, header_h, 0.80, 0.05, 0.05, 1.0, 12.0)
    vise.ui.draw_text(px + pw * 0.04, py + header_h * 0.28, "▶ " .. APP_LABEL, 1.0, 1.0, 1.0, 1.0)

    if mode == "watch" and VIDEOS[watching] then
        local v = VIDEOS[watching]
        local body_y = py + header_h + ph * 0.04
        -- "Écran vidéo" avec vignette colorée et bouton lecture.
        local vid_h = ph * 0.42
        vise.ui.draw_rect(px + pw * 0.05, body_y, pw * 0.90, vid_h, v.tint[1], v.tint[2], v.tint[3], 1.0, 8.0)
        local cx = px + pw * 0.05 + pw * 0.45
        local cy = body_y + vid_h * 0.5
        local r = vid_h * 0.16
        vise.ui.draw_rect(cx - r, cy - r * 0.6, r * 2, r * 1.2, 0.9, 0.9, 0.9, 0.95, 6.0)
        vise.ui.draw_text(px + pw * 0.05, body_y + vid_h + ph * 0.02, v.title, 1.0, 1.0, 1.0, 1.0)
        vise.ui.draw_text(px + pw * 0.05, body_y + vid_h + ph * 0.055, v.channel .. "  •  " .. v.views, 0.75, 0.75, 0.75, 1.0)
        -- Barre de progression.
        local bar_y = py + ph - ph * 0.07
        vise.ui.draw_rect(px + pw * 0.05, bar_y, pw * 0.90, ph * 0.018, 0.25, 0.25, 0.25, 1.0, 2.0)
        local ratio = math.clamp(progress / 30.0, 0.0, 1.0)
        vise.ui.draw_rect(px + pw * 0.05, bar_y, pw * 0.90 * ratio, ph * 0.018, 0.85, 0.05, 0.05, 1.0, 2.0)
    else
        -- Liste des vidéos façon page d'accueil YouTube.
        local row_h = ph * 0.145
        local y = py + header_h + ph * 0.03
        for i, v in ipairs(VIDEOS) do
            if y + row_h > py + ph - ph * 0.03 then
                break
            end
            -- Vignette (image optionnelle, sinon rectangle coloré).
            local thumb_w = pw * 0.34
            local drawn = pcall(
                vise.ui.draw_image,
                "youtube_assets/thumb" .. i .. ".png",
                px + pw * 0.05,
                y,
                thumb_w,
                row_h * 0.82,
                1, 1, 1, 1
            )
            if not drawn then
                vise.ui.draw_rect(px + pw * 0.05, y, thumb_w, row_h * 0.82, v.tint[1], v.tint[2], v.tint[3], 1.0, 6.0)
            end
            -- Petit bouton lecture sur la vignette.
            local pr = row_h * 0.10
            vise.ui.draw_rect(px + pw * 0.05 + thumb_w * 0.5 - pr, y + row_h * 0.41 - pr * 0.6, pr * 2, pr * 1.2, 0.85, 0.05, 0.05, 0.9, 4.0)
            -- Titre + chaîne.
            vise.ui.draw_text(px + pw * 0.44, y + row_h * 0.05, v.title, 1.0, 1.0, 1.0, 1.0)
            vise.ui.draw_text(px + pw * 0.44, y + row_h * 0.42, v.channel, 0.72, 0.72, 0.72, 1.0)
            vise.ui.draw_text(px + pw * 0.44, y + row_h * 0.66, v.views .. "  •  " .. v.duration, 0.60, 0.60, 0.60, 1.0)
            y = y + row_h
        end
    end
end

vise.ui.on_hud(function()
    local show = force_overlay or (phone_open and mode ~= "off") or (phone_open and screen_rect ~= nil and app_registered)
    if not show then
        return
    end

    local px, py, pw, ph
    if screen_rect and phone_open then
        px = screen_rect.x * HUD_W
        py = screen_rect.y * HUD_H
        pw = screen_rect.w * HUD_W
        ph = screen_rect.h * HUD_H
    else
        -- Panneau flottant centré quand le téléphone n'est pas ouvert (F9).
        pw = HUD_W * 0.20
        ph = HUD_H * 0.62
        px = (HUD_W - pw) * 0.5
        py = (HUD_H - ph) * 0.5
    end

    draw_phone_panel(px, py, pw, ph)
end)

vise.ui.on_menu(function()
    vise.ui.window("YouTube Phone", function()
        vise.ui.text("Affiche YouTube sur le téléphone du personnage.")
        force_overlay = vise.ui.checkbox("Forcer l'affichage (F9)", force_overlay)
        if vise.ui.button("Ouvrir l'app YouTube") then
            open_browse_page()
        end
    end, { x = 420, y = 200, w = 320, h = 150, bg = { 0.08, 0.08, 0.09, 0.92 } })
end)

log("chargé — appuie sur " .. TOGGLE_KEY .. " ou ouvre le téléphone et lance « " .. APP_LABEL .. " »")
