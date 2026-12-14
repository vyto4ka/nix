local home = os.getenv("HOME")

-- Перекрываем апстримный input.lua раскладкой us,ru,
-- отключаем авто-переключение в HDR на полном экране (предупреждение 10-bit на 8-битном eDP-1),
-- включаем direct scanout для полноэкранного видео/окон и убираем мыло в XWayland на OLED 2880x1800 (scale 1.5)
hl.config({
    input = {
        kb_layout  = "us,ru",
        kb_options = "",
    },
    render = {
        cm_auto_hdr    = 0,
        direct_scanout = 1,
    },
    xwayland = {
        force_zero_scaling = true,
    },
})

-- Переключение раскладки строго по Win+Space (без XKB grp:win_space_toggle,
-- который срабатывал при SUPER+ALT+Space и CTRL+SUPER+Space)
hl.bind("SUPER + Space", hl.dsp.exec_cmd("hyprctl switchxkblayout all next"), { locked = true })

-- Более быстрые и лёгкие анимации (меньше кадров перерисовки при сохранении плавности)
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.5, bezier = "emphasizedDecel", style = "slide" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 2, bezier = "emphasizedAccel", style = "slide" })
hl.animation({ leaf = "fadeLayers", enabled = true, speed = 2.5, bezier = "standard" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.5, bezier = "emphasizedDecel" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2, bezier = "emphasizedAccel" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3, bezier = "standard" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.5, bezier = "standard" })
hl.animation({
    leaf    = "specialWorkspace",
    enabled = true,
    speed   = 2.5,
    bezier  = "specialWorkSwitch",
    style   = "slidefadevert 10%",
})
hl.animation({ leaf = "fade", enabled = true, speed = 3, bezier = "standard" })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 3, bezier = "standard" })
hl.animation({ leaf = "border", enabled = true, speed = 3, bezier = "standard" })

-- Стартовый масштаб встроенной OLED-панели до применения профиля hyprdynamicmonitors,
-- чтобы избежать скачка масштаба 1.0 -> 1.5 в первую секунду входа
hl.monitor({
    output   = "eDP-1",
    mode     = "highrr",
    position = "auto",
    scale    = 1.5,
})

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Чтение ~/.config/hypr/monitors.conf, генерируемого hyprdynamicmonitors (и его TUI),
-- с переводом директив monitor=... в нативные вызовы hl.monitor() для Hyprland 0.57+ Lua
local function apply_dynamic_monitors(conf_path)
    local f = io.open(conf_path, "r")
    if not f then
        return
    end

    for raw_line in f:lines() do
        local line = trim(raw_line:gsub("#.*$", ""))
        local rhs = line:match("^monitor%s*=%s*(.+)$")
        if rhs then
            local parts = {}
            for token in rhs:gmatch("[^,]+") do
                parts[#parts + 1] = trim(token)
            end

            local output = parts[1]
            local mode = parts[2]
            if output and mode then
                if mode == "disable" or mode == "disabled" then
                    hl.monitor({
                        output   = output,
                        disabled = true,
                    })
                else
                    local spec = {
                        output   = output,
                        mode     = mode,
                        position = parts[3] or "auto",
                        scale    = tonumber(parts[4]) or parts[4] or 1,
                    }

                    local i = 5
                    while i <= #parts do
                        local key = parts[i]
                        local val = parts[i + 1]
                        if key == "transform" and val then
                            spec.transform = tonumber(val) or val
                            i = i + 2
                        elseif key == "mirror" and val then
                            spec.mirror = val
                            i = i + 2
                        elseif key == "bitdepth" and val then
                            spec.bitdepth = tonumber(val) or val
                            i = i + 2
                        elseif key == "vrr" and val then
                            spec.vrr = tonumber(val) or val
                            i = i + 2
                        else
                            i = i + 1
                        end
                    end

                    hl.monitor(spec)
                end
            end
        end
    end

    f:close()
end

apply_dynamic_monitors(home .. "/.config/hypr/monitors.conf")

-- Отключаем fade-анимацию слоёв slurp и hyprpicker, чтобы рамка выделения не попадала на снимок
hl.layer_rule({ match = { namespace = "selection|hyprpicker" }, no_anim = true })

-- Скриншот выбранной области с фризом экрана сразу в буфер обмена
hl.bind(
    "SUPER + SHIFT + Q",
    hl.dsp.exec_cmd("pgrep -x slurp >/dev/null || hyprshot -m region --clipboard-only --freeze")
)

-- Быстрое переключение блюра одним нажатием Win+Shift+B (нативный Lua API Hyprland 0.57+)
local blur_enabled = true
hl.bind("SUPER + SHIFT + B", function()
    blur_enabled = not blur_enabled
    hl.config({
        decoration = {
            blur = {
                enabled = blur_enabled,
            },
        },
    })
    hl.exec_cmd(
        blur_enabled and 'notify-send -t 1500 "Hyprland" "Блюр включён"'
            or 'notify-send -t 1500 "Hyprland" "Блюр выключен"'
    )
end)

-- Отдельный special workspace для AyuGram по Win+A (без блюра и принудительной прозрачности)
hl.window_rule({
    match     = { class = "^(com|org)\\.ayugram\\.desktop$|[Aa]yu[Gg]ram" },
    workspace = "special:ayugram",
    no_blur   = true,
    opaque    = true,
})
hl.bind("SUPER + A", function()
    local active_ws = hl.get_active_special_workspace()
    if active_ws and active_ws.name == "special:ayugram" then
        hl.dispatch(hl.dsp.workspace.toggle_special("ayugram"))
        return
    end

    local has_ayugram = false
    for _, w in ipairs(hl.get_windows() or {}) do
        if w.class and w.class:lower():find("ayugram", 1, true) then
            has_ayugram = true
            if not w.workspace or w.workspace.name ~= "special:ayugram" then
                hl.dispatch(hl.dsp.window.move({
                    window = "address:" .. w.address,
                    workspace = "special:ayugram",
                    follow = false,
                }))
            end
        end
    end

    if not has_ayugram then
        hl.dispatch(hl.dsp.exec_cmd("AyuGram", { workspace = "special:ayugram" }))
    end
    hl.dispatch(hl.dsp.workspace.toggle_special("ayugram"))
end)

-- Привязка окон Obsidian к спецворкспейсу special:todo (открывается и сворачивается по Win+R)
hl.window_rule({
    match     = { class = "^(md\\.obsidian\\.)?[Oo]bsidian$" },
    workspace = "special:todo",
})

-- Компактное плавающее окно Cisco Secure Client (vpnui и диалог SSO acwebhelper)
hl.window_rule({
    match = { class = "^(com\\.cisco\\.|vpnui$|acwebhelper$)" },
    float = true,
})

-- «Картинка в картинке» (Chrome / Zen в русской локали):
-- апстримный rules.lua матчит только английский заголовок Picture-in-Picture,
-- из-за чего окно не закрепляется (pin), уезжает с воркспейсами и уходит под special:ayugram.
-- keep_aspect_ratio сознательно не включаем: в Hyprland оно фиксирует текущий прямоугольник окна
-- (а не пропорции видео) и ломает сжатие за одну грань.
hl.window_rule({
    match = { title = "^(К|к)артинка в (К|к)артинке$" },
    move  = "(monitor_w*0.98-window_w) (monitor_h*0.97-window_h)",
    float = true,
    pin   = true,
})

local function is_pip_window(w)
    if not w or not w.title then
        return false
    end
    return w.title == "Картинка в картинке"
        or w.title == "Картинка в Картинке"
        or w.title:match("^Picture[- ]in[- ][Pp]icture$") ~= nil
end

-- Гарантируем pin и вывод со special-воркспейса (если PiP открыли поверх special:ayugram,
-- сменили заголовок после открытия или окно уже открыто на момент hyprctl reload)
local function ensure_pip_pinned(w)
    if not is_pip_window(w) then
        return
    end
    if not w.floating then
        hl.dispatch(hl.dsp.window.float({ action = "on", window = w }))
    end
    if not w.pinned then
        hl.dispatch(hl.dsp.window.pin({ action = "on", window = w }))
    end
    if w.workspace and w.workspace.special and w.monitor and w.monitor.active_workspace then
        hl.dispatch(hl.dsp.window.move({
            window    = w,
            workspace = w.monitor.active_workspace,
            follow    = false,
        }))
    end
end

hl.on("window.open", ensure_pip_pinned)
hl.on("window.title", ensure_pip_pinned)
hl.on("config.reloaded", function()
    for _, w in ipairs(hl.get_windows() or {}) do
        ensure_pip_pinned(w)
    end
end)

-- Однократная первичная инициализация цветовой схемы строго внутри живой D-Bus сессии
-- (чтобы dconf write успешно выставил тему GTK, иконки и color-scheme)
hl.on("hyprland.start", function()
    hl.exec_cmd("xdg-user-dirs-update")
    hl.exec_cmd(
        'test -f "${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/scheme.json" || caelestia scheme set -n caelestia -m dark'
    )
end)
