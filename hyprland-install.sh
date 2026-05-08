#!/usr/bin/env bash
# ================================================================
#  Hyprland Stack Kurulum Scripti
#  Hedef  : Ubuntu 24.04 LTS minimal/server
#  Nvidia : proprietary driver + Wayland yamaları
#  Tema   : Catppuccin Mocha
#  Klavye : gb (UK)
#
#  VM'de çalışırsa → Liquorix + Nvidia atlanır
#  Bare-metal'de   → her şey kurulur
#
#  Kullanım: sudo bash hyprland-install.sh
# ================================================================

set -euo pipefail

RED='\033[0;31m'; GRN='\033[0;32m'; YLW='\033[1;33m'
BLU='\033[0;34m'; PRP='\033[0;35m'; CYN='\033[0;36m'; RST='\033[0m'

log()  { echo -e "${GRN}[✓]${RST} $*"; }
info() { echo -e "${BLU}[→]${RST} $*"; }
warn() { echo -e "${YLW}[!]${RST} $*"; }
err()  { echo -e "${RED}[✗]${RST} $*" >&2; exit 1; }
step() { echo -e "\n${PRP}════════════════════════════════════${RST}";
         echo -e "${PRP}  $*${RST}";
         echo -e "${PRP}════════════════════════════════════${RST}\n"; }

[[ $EUID -ne 0 ]] && err "Root gerekli: sudo bash $0"

REAL_USER="${SUDO_USER:-$(logname 2>/dev/null || echo '')}"
[[ -z "$REAL_USER" || "$REAL_USER" == "root" ]] && \
  err "SUDO_USER tespit edilemedi. 'sudo bash hyprland-install.sh' kullan."
REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)

IS_VM=false
VIRT=$(systemd-detect-virt 2>/dev/null || echo "none")
if [[ "$VIRT" != "none" ]]; then
  IS_VM=true
  warn "VM ortamı tespit edildi: $VIRT"
  warn "Liquorix kernel ve Nvidia sürücüsü atlanacak."
fi

echo ""
echo -e "${PRP}  ╔══════════════════════════════════════════╗${RST}"
echo -e "${PRP}  ║      Hyprland Full Stack Kurulumu        ║${RST}"
echo -e "${PRP}  ║      Catppuccin Mocha · Nvidia · UK      ║${RST}"
echo -e "${PRP}  ╚══════════════════════════════════════════╝${RST}"
echo ""
echo -e "  Kullanıcı : ${CYN}$REAL_USER${RST} ($REAL_HOME)"
echo -e "  Ortam     : ${CYN}$([ "$IS_VM" = true ] && echo "Sanal Makine ($VIRT)" || echo "Bare-metal")${RST}"
echo ""
read -rp "  Kuruluma başlansın mı? [e/H] " CONFIRM
[[ "$CONFIRM" =~ ^[Ee]$ ]] || { info "İptal edildi."; exit 0; }

# ================================================================
step "1 · Sistem güncellemesi"
# ================================================================
apt-get update -qq
apt-get upgrade -y -qq
apt-get install -y -qq \
  curl wget git gpg ca-certificates \
  software-properties-common apt-transport-https \
  build-essential pkg-config cmake ninja-build meson \
  xdg-user-dirs xdg-utils upower acpi
log "Sistem güncellendi."

# ================================================================
step "2 · dbus-broker"
# ================================================================
apt-get install -y -qq dbus-broker dbus-user-session
systemctl disable dbus.service        2>/dev/null || true
systemctl enable  dbus-broker.service 2>/dev/null || true
log "dbus-broker etkinleştirildi."

# ================================================================
step "3 · Liquorix Kernel  [bare-metal only]"
# ================================================================
if [[ "$IS_VM" == true ]]; then
  warn "VM → Liquorix atlandı. Bare-metal'de otomatik kurulacak."
else
  info "Liquorix PPA ekleniyor..."
  add-apt-repository -y ppa:damentz/liquorix
  apt-get update -qq
  apt-get install -y -qq linux-image-liquorix-amd64 linux-headers-liquorix-amd64
  log "Liquorix kernel kuruldu."
fi

# ================================================================
step "4 · Nvidia Proprietary Driver  [bare-metal only]"
# ================================================================
if [[ "$IS_VM" == true ]]; then
  warn "VM → Nvidia sürücüsü atlandı."
else
  info "Nvidia sürücüsü tespit ediliyor..."
  apt-get install -y -qq ubuntu-drivers-common
  NVIDIA_PKG=$(ubuntu-drivers devices 2>/dev/null \
    | grep -oP 'nvidia-driver-\d+' | sort -t- -k3 -rn | head -1)

  if [[ -z "$NVIDIA_PKG" ]]; then
    warn "Nvidia GPU tespit edilemedi — elle kontrol et: ubuntu-drivers devices"
  else
    info "Kurulacak: $NVIDIA_PKG"
    NV_VER="${NVIDIA_PKG##*-}"
    apt-get install -y -qq \
      "$NVIDIA_PKG" \
      nvidia-settings \
      libvulkan1 vulkan-tools \
      "libnvidia-gl-${NV_VER}" 2>/dev/null || \
      apt-get install -y -qq "$NVIDIA_PKG" nvidia-settings libvulkan1 vulkan-tools

    mkdir -p /etc/modprobe.d
    cat > /etc/modprobe.d/nvidia.conf <<'NVCFG'
options nvidia-drm modeset=1
options nvidia NVreg_PreserveVideoMemoryAllocations=1
NVCFG
    update-initramfs -u -k all 2>/dev/null || true
    log "Nvidia $NVIDIA_PKG kuruldu, DRM modeset=1 ayarlandı."
  fi
fi

# ================================================================
step "5 · Wayland + Hyprland"
# ================================================================
apt-get install -y -qq \
  libwayland-dev libwayland-client0 libwayland-server0 \
  wayland-protocols \
  libxkbcommon-dev libxkbcommon-x11-0 \
  libinput-dev libinput10 \
  libdrm-dev libgbm-dev libegl-dev libgles2 \
  libpixman-1-dev libpango1.0-dev \
  libseat-dev libseat1 seatd \
  hwdata glslang-tools

info "Hyprland PPA ekleniyor..."
add-apt-repository -y ppa:hyprwm/hyprland 2>/dev/null || \
  warn "Hyprland PPA eklenemedi → https://wiki.hyprland.org/Getting-Started/Installation/"
apt-get update -qq
apt-get install -y -qq hyprland
log "Hyprland kuruldu."

# ================================================================
step "6 · SDDM"
# ================================================================
apt-get install -y -qq sddm

mkdir -p /etc/sddm.conf.d
cat > /etc/sddm.conf.d/hyprland.conf <<'SDDMCFG'
[General]
DisplayServer=wayland
SDDMCFG

mkdir -p /usr/share/wayland-sessions
cat > /usr/share/wayland-sessions/hyprland.desktop <<'SESS'
[Desktop Entry]
Name=Hyprland
Comment=An intelligent dynamic tiling Wayland compositor
Exec=Hyprland
Type=Application
SESS

systemctl enable sddm
log "SDDM kuruldu ve etkinleştirildi."

# ================================================================
step "7 · PipeWire + WirePlumber"
# ================================================================
apt-get install -y -qq \
  pipewire pipewire-audio pipewire-pulse pipewire-alsa pipewire-jack \
  wireplumber libspa-0.2-bluetooth \
  pavucontrol qpwgraph playerctl

sudo -u "$REAL_USER" bash -c '
  systemctl --user disable pulseaudio.service pulseaudio.socket 2>/dev/null || true
  systemctl --user mask pulseaudio 2>/dev/null || true
  systemctl --user enable pipewire pipewire-pulse wireplumber 2>/dev/null || true
' || warn "PipeWire user servisleri → reboot sonrası: systemctl --user enable pipewire pipewire-pulse wireplumber"
log "PipeWire + WirePlumber kuruldu."

# ================================================================
step "8 · XDG Portal + systemd-logind"
# ================================================================
apt-get install -y -qq \
  xdg-desktop-portal \
  xdg-desktop-portal-hyprland \
  xdg-desktop-portal-gtk \
  xdg-user-dirs-gtk \
  systemd-logind
log "XDG Portal kuruldu."

# ================================================================
step "9 · Qt Toolkit + Polkit KDE"
# ================================================================
apt-get install -y -qq \
  qt6-wayland qt6-base-dev libqt6waylandclient6 \
  qt5-wayland qtwayland5 \
  breeze-cursor-theme adwaita-icon-theme-full \
  polkit-kde-agent-1
log "Qt + Polkit KDE kuruldu."

# ================================================================
step "10 · SwayNotificationCenter"
# ================================================================
apt-get install -y -qq sway-notification-center
log "SwayNC kuruldu."

# ================================================================
step "11 · Kitty Terminal"
# ================================================================
apt-get install -y -qq kitty
log "Kitty kuruldu."

# ================================================================
step "12 · Rofi (Wayland)"
# ================================================================
apt-get install -y -qq rofi-wayland 2>/dev/null || apt-get install -y -qq rofi
log "Rofi kuruldu."

# ================================================================
step "13 · SWWW (Wallpaper Daemon)"
# ================================================================
info "SWWW indiriliyor..."
SWWW_VER=$(curl -s https://api.github.com/repos/LGFae/swww/releases/latest \
  | grep '"tag_name"' | cut -d'"' -f4)
if [[ -n "$SWWW_VER" ]]; then
  SWWW_URL="https://github.com/LGFae/swww/releases/download/${SWWW_VER}/swww-${SWWW_VER}-x86_64-unknown-linux-musl.tar.gz"
  wget -qO /tmp/swww.tar.gz "$SWWW_URL"
  tar -xzf /tmp/swww.tar.gz -C /tmp/
  find /tmp -maxdepth 2 -name "swww" -type f -exec install -m755 {} /usr/local/bin/swww \;
  find /tmp -maxdepth 2 -name "swww-daemon" -type f -exec install -m755 {} /usr/local/bin/swww-daemon \;
  rm -f /tmp/swww.tar.gz
  log "SWWW $SWWW_VER kuruldu."
else
  warn "SWWW indirilemedi → https://github.com/LGFae/swww"
fi

# ================================================================
step "14 · Eww (Widget System)"
# ================================================================
info "Eww indiriliyor..."
EWW_URL="https://github.com/elkowar/eww/releases/latest/download/eww-wayland"
wget -qO /usr/local/bin/eww "$EWW_URL" 2>/dev/null && \
  chmod +x /usr/local/bin/eww && log "Eww kuruldu." || \
  warn "Eww indirilemedi → https://github.com/elkowar/eww/releases"

# ================================================================
step "15 · Thunar Dosya Yöneticisi"
# ================================================================
apt-get install -y -qq thunar gvfs gvfs-backends tumbler
log "Thunar kuruldu."

# ================================================================
step "16 · Grim + Slurp + Grimshot"
# ================================================================
apt-get install -y -qq grim slurp
curl -sL "https://raw.githubusercontent.com/OctopusET/sway-contrib/master/grimshot" \
  -o /usr/local/bin/grimshot 2>/dev/null && \
  chmod +x /usr/local/bin/grimshot && \
  log "Grim + Slurp + Grimshot kuruldu." || \
  warn "Grimshot indirilemedi, grim+slurp yine de çalışır."

# ================================================================
step "17 · Hyprlock (Ekran Kilidi)"
# ================================================================
apt-get install -y -qq hyprlock 2>/dev/null || \
  warn "Hyprlock paketi bulunamadı → https://github.com/hyprwm/hyprlock"
log "Hyprlock kuruldu."

# ================================================================
step "18 · wl-clipboard + cliphist"
# ================================================================
apt-get install -y -qq wl-clipboard
CLIP_URL="https://github.com/sentriz/cliphist/releases/latest/download/linux_amd64"
wget -qO /usr/local/bin/cliphist "$CLIP_URL" 2>/dev/null && \
  chmod +x /usr/local/bin/cliphist && \
  log "wl-clipboard + cliphist kuruldu." || \
  warn "cliphist indirilemedi → https://github.com/sentriz/cliphist"

# ================================================================
step "19 · Fontlar: JetBrainsMono Nerd Font + FiraCode"
# ================================================================
apt-get install -y -qq fonts-firacode

info "JetBrainsMono Nerd Font indiriliyor..."
NF_VER=$(curl -s https://api.github.com/repos/ryanoasis/nerd-fonts/releases/latest \
  | grep '"tag_name"' | cut -d'"' -f4)
if [[ -n "$NF_VER" ]]; then
  mkdir -p /usr/local/share/fonts/nerd-fonts
  wget -qO /tmp/JetBrainsMono.tar.xz \
    "https://github.com/ryanoasis/nerd-fonts/releases/download/${NF_VER}/JetBrainsMono.tar.xz"
  tar -xf /tmp/JetBrainsMono.tar.xz -C /usr/local/share/fonts/nerd-fonts/ 2>/dev/null || true
  rm -f /tmp/JetBrainsMono.tar.xz
  fc-cache -f
  log "JetBrainsMono Nerd Font + FiraCode kuruldu."
else
  warn "Nerd Fonts indirilemedi, FiraCode yine de kuruldu."
fi

# ================================================================
step "20 · btop"
# ================================================================
apt-get install -y -qq btop
log "btop kuruldu."

# ================================================================
step "21 · Zsh + Oh-My-Zsh"
# ================================================================
apt-get install -y -qq zsh zsh-autosuggestions zsh-syntax-highlighting

info "Oh-My-Zsh kuruluyor ($REAL_USER için)..."
sudo -u "$REAL_USER" sh -c \
  'RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"' \
  2>/dev/null || warn "Oh-My-Zsh kurulamadı, interneti kontrol et."

ZSHRC="$REAL_HOME/.zshrc"
if [[ -f "$ZSHRC" ]]; then
  sed -i 's/^plugins=.*/plugins=(git zsh-autosuggestions zsh-syntax-highlighting z sudo)/' "$ZSHRC"
  chown "$REAL_USER:$REAL_USER" "$ZSHRC"
fi
chsh -s "$(which zsh)" "$REAL_USER"
log "Zsh + Oh-My-Zsh kuruldu."

# ================================================================
step "22 · Ortam değişkenleri"
# ================================================================
sed -i '/# Wayland \/ Hyprland/,/^$/d' /etc/environment 2>/dev/null || true

cat >> /etc/environment <<'ENVBLOCK'

# Wayland / Hyprland ortam değişkenleri
XDG_SESSION_TYPE=wayland
XDG_SESSION_DESKTOP=Hyprland
XDG_CURRENT_DESKTOP=Hyprland
QT_QPA_PLATFORM=wayland;xcb
QT_WAYLAND_DISABLE_WINDOWDECORATION=1
GDK_BACKEND=wayland,x11
MOZ_ENABLE_WAYLAND=1
SDL_VIDEODRIVER=wayland
_JAVA_AWT_WM_NONREPARENTING=1
XCURSOR_SIZE=24
XCURSOR_THEME=breeze_cursors
ENVBLOCK

if [[ "$IS_VM" == false ]]; then
  cat >> /etc/environment <<'NVENV'
LIBVA_DRIVER_NAME=nvidia
GBM_BACKEND=nvidia-drm
__GLX_VENDOR_LIBRARY_NAME=nvidia
WLR_NO_HARDWARE_CURSORS=1
NVENV
  log "Nvidia Wayland ortam değişkenleri eklendi."
fi
log "/etc/environment güncellendi."

# ================================================================
# KONFİGÜRASYON DOSYALARI
# ================================================================

CONF="$REAL_HOME/.config"

# ── Hyprland ────────────────────────────────────────────────────
step "Konfigürasyon: Hyprland"
mkdir -p "$CONF/hypr"

cat > "$CONF/hypr/hyprland.conf" <<'HYPR'
# ================================================
#  Hyprland Konfigürasyonu — Catppuccin Mocha
# ================================================

$base     = rgb(1e1e2e)
$surface  = rgb(313244)
$text     = rgb(cdd6f4)
$mauve    = rgb(cba6f7)
$blue     = rgb(89b4fa)
$red      = rgb(f38ba8)

monitor=,preferred,auto,1

$terminal    = kitty
$fileManager = thunar
$menu        = rofi -show drun
$lock        = hyprlock

exec-once = swww-daemon
exec-once = swaync
exec-once = /usr/lib/polkit-kde-authentication-agent-1
exec-once = wl-paste --watch cliphist store
exec-once = dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP

general {
    gaps_in             = 5
    gaps_out            = 10
    border_size         = 2
    col.active_border   = $mauve $blue 45deg
    col.inactive_border = $surface
    layout              = dwindle
    allow_tearing       = false
}

decoration {
    rounding = 12
    blur {
        enabled           = true
        size              = 8
        passes            = 3
        new_optimizations = true
    }
    drop_shadow         = true
    shadow_range        = 10
    shadow_render_power = 3
    col.shadow          = rgba(1e1e2eee)
}

animations {
    enabled = true
    bezier  = smooth, 0.05, 0.9, 0.1, 1.05
    bezier  = snap,   0.68,-0.55,0.27,1.55

    animation = windows,    1, 6, smooth
    animation = windowsOut, 1, 5, default, popin 80%
    animation = border,     1, 10, default
    animation = fade,       1, 6, default
    animation = workspaces, 1, 5, snap
}

dwindle {
    pseudotile     = true
    preserve_split = true
}

input {
    kb_layout    = gb
    follow_mouse = 1
    sensitivity  = 0
    touchpad { natural_scroll = true }
}

gestures {
    workspace_swipe         = true
    workspace_swipe_fingers = 3
}

misc {
    disable_hyprland_logo    = true
    disable_splash_rendering = true
    mouse_move_enables_dpms  = true
    key_press_enables_dpms   = true
}

$mod = SUPER

bind = $mod,       Return, exec, $terminal
bind = $mod,       E,      exec, $fileManager
bind = $mod,       Space,  exec, $menu
bind = $mod,       L,      exec, $lock
bind = $mod,       Q,      killactive
bind = $mod SHIFT, E,      exit
bind = $mod,       F,      togglefloating
bind = $mod,       P,      pseudo
bind = $mod,       J,      togglesplit
bind = $mod,       M,      fullscreen

bind = $mod, V,      exec, cliphist list | rofi -dmenu | cliphist decode | wl-copy
bind = $mod, N,      exec, swaync-client -t

bind  = ,      Print, exec, grimshot copy area
bind  = SHIFT, Print, exec, grimshot copy screen
bind  = $mod,  Print, exec, grimshot save area ~/Pictures/Screenshots/

bind = , XF86AudioRaiseVolume, exec, wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+
bind = , XF86AudioLowerVolume, exec, wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
bind = , XF86AudioMute,        exec, wpctl set-mute   @DEFAULT_AUDIO_SINK@ toggle
bind = , XF86AudioPlay,        exec, playerctl play-pause
bind = , XF86AudioNext,        exec, playerctl next
bind = , XF86AudioPrev,        exec, playerctl prev
bind = , XF86MonBrightnessUp,   exec, brightnessctl set 10%+
bind = , XF86MonBrightnessDown, exec, brightnessctl set 10%-

bind = $mod, left,  movefocus, l
bind = $mod, right, movefocus, r
bind = $mod, up,    movefocus, u
bind = $mod, down,  movefocus, d

bind = $mod, 1, workspace, 1
bind = $mod, 2, workspace, 2
bind = $mod, 3, workspace, 3
bind = $mod, 4, workspace, 4
bind = $mod, 5, workspace, 5
bind = $mod, 6, workspace, 6
bind = $mod, 7, workspace, 7
bind = $mod, 8, workspace, 8
bind = $mod, 9, workspace, 9
bind = $mod, 0, workspace, 10

bind = $mod SHIFT, 1, movetoworkspace, 1
bind = $mod SHIFT, 2, movetoworkspace, 2
bind = $mod SHIFT, 3, movetoworkspace, 3
bind = $mod SHIFT, 4, movetoworkspace, 4
bind = $mod SHIFT, 5, movetoworkspace, 5
bind = $mod SHIFT, 6, movetoworkspace, 6
bind = $mod SHIFT, 7, movetoworkspace, 7
bind = $mod SHIFT, 8, movetoworkspace, 8
bind = $mod SHIFT, 9, movetoworkspace, 9
bind = $mod SHIFT, 0, movetoworkspace, 10

bindm = $mod, mouse:272, movewindow
bindm = $mod, mouse:273, resizewindow
HYPR

# ── Hyprlock ────────────────────────────────────────────────────
cat > "$CONF/hypr/hyprlock.conf" <<'HLOCK'
background {
    monitor     =
    color       = rgb(1e1e2e)
    blur_passes = 3
    blur_size   = 8
}

input-field {
    monitor           =
    size              = 300, 50
    position          = 0, -80
    halign            = center
    valign            = center
    outline_thickness = 2
    outer_color       = rgb(cba6f7)
    inner_color       = rgb(313244)
    font_color        = rgb(cdd6f4)
    fade_on_empty     = true
    placeholder_text  = <i>Şifre...</i>
    dots_center       = true
}

label {
    monitor     =
    text        = cmd[update:1000] echo "<b>$(date +"%H:%M")</b>"
    color       = rgb(cdd6f4)
    font_size   = 64
    font_family = JetBrainsMono Nerd Font
    position    = 0, 160
    halign      = center
    valign      = center
}

label {
    monitor     =
    text        = cmd[update:1000] echo "$(date +"%A, %d %B %Y")"
    color       = rgb(a6adc8)
    font_size   = 20
    font_family = JetBrainsMono Nerd Font
    position    = 0, 80
    halign      = center
    valign      = center
}
HLOCK

# ── SwayNC (Catppuccin Mocha) ────────────────────────────────────
mkdir -p "$CONF/swaync"
cat > "$CONF/swaync/config.json" <<'SWNC'
{
  "$schema": "/etc/xdg/swaync/configSchema.json",
  "positionX": "right",
  "positionY": "top",
  "layer": "overlay",
  "control-center-margin-top": 10,
  "control-center-margin-bottom": 10,
  "control-center-margin-right": 10,
  "notification-icon-size": 64,
  "timeout": 5,
  "timeout-low": 2,
  "timeout-critical": 0,
  "fit-to-screen": false,
  "control-center-width": 350,
  "notification-window-width": 380,
  "keyboard-shortcuts": true,
  "transition-time": 200,
  "hide-on-action": true
}
SWNC

cat > "$CONF/swaync/style.css" <<'SWNCSS'
* { font-family: "JetBrainsMono Nerd Font", monospace; }

.control-center,
.notification-window {
    background: #1e1e2e;
    border-radius: 12px;
}

.notification {
    background:    #313244;
    border-radius: 10px;
    border:        1px solid #45475a;
    color:         #cdd6f4;
    margin:        6px;
    padding:       12px;
}

.notification:hover { background: #45475a; }

.notification-action {
    background:    #45475a;
    border-radius: 6px;
    color:         #cdd6f4;
}

.notification-action:hover { background: #585b70; }

.close-button {
    background:    #f38ba8;
    border-radius: 50%;
    color:         #1e1e2e;
}

.close-button:hover { background: #eba0ac; }

.blank-window { background: transparent; }

.widget-title > label {
    color:       #cba6f7;
    font-size:   18px;
    font-weight: bold;
}
SWNCSS

# ── Rofi (Catppuccin Mocha) ──────────────────────────────────────
mkdir -p "$CONF/rofi"
cat > "$CONF/rofi/config.rasi" <<'ROFI'
configuration {
    modi:              "drun,run,window";
    font:              "JetBrainsMono Nerd Font 13";
    show-icons:        true;
    drun-display-format: "{name}";
    display-drun:      " Apps";
    display-run:       " Run";
    display-window:    " Windows";
}

* {
    bg:     #1e1e2e;
    bg2:    #313244;
    border: #cba6f7;
    text:   #cdd6f4;
    text2:  #a6adc8;
    accent: #cba6f7;
}

window {
    background-color: @bg;
    border:           2px;
    border-color:     @border;
    border-radius:    12px;
    width:            500px;
}

mainbox { children: [inputbar, listview]; }

inputbar {
    background-color: @bg2;
    border-radius:    10px;
    margin:           10px 10px 5px;
    padding:          8px 12px;
    children:         [prompt, entry];
}

prompt {
    background-color: transparent;
    text-color:       @accent;
    padding:          0 8px 0 0;
}

entry {
    background-color: transparent;
    text-color:       @text;
    placeholder:      "Ara...";
    placeholder-color:@text2;
}

listview {
    background-color: transparent;
    margin:           5px 10px 10px;
    spacing:          4px;
}

element {
    background-color: transparent;
    border-radius:    8px;
    padding:          8px 10px;
}

element selected {
    background-color: @bg2;
    text-color:       @accent;
}

element-text {
    background-color: transparent;
    text-color:       inherit;
}

element-icon {
    background-color: transparent;
    size:             24px;
}
ROFI

# ── Kitty (Catppuccin Mocha) ─────────────────────────────────────
mkdir -p "$CONF/kitty"
cat > "$CONF/kitty/kitty.conf" <<'KITTY'
font_family      JetBrainsMono Nerd Font
bold_font        JetBrainsMono Nerd Font Bold
italic_font      JetBrainsMono Nerd Font Italic
font_size        13.0

foreground           #cdd6f4
background           #1e1e2e
selection_foreground #1e1e2e
selection_background #f5c2e7

cursor           #f5e0dc
cursor_text_color #1e1e2e

color0  #45475a
color1  #f38ba8
color2  #a6e3a1
color3  #f9e2af
color4  #89b4fa
color5  #f5c2e7
color6  #94e2d5
color7  #bac2de
color8  #585b70
color9  #f38ba8
color10 #a6e3a1
color11 #f9e2af
color12 #89b4fa
color13 #f5c2e7
color14 #94e2d5
color15 #a6adc8

background_opacity    0.92
window_padding_width  10
confirm_os_window_close 0
enable_audio_bell     no

tab_bar_style           powerline
tab_powerline_style     slanted
active_tab_foreground   #1e1e2e
active_tab_background   #cba6f7
inactive_tab_foreground #cdd6f4
inactive_tab_background #313244
KITTY

# ── Eww ─────────────────────────────────────────────────────────
mkdir -p "$CONF/eww"
cat > "$CONF/eww/eww.yuck" <<'EWWYUCK'
(defpoll time-poll :interval "1s" "date +%H:%M")
(defpoll date-poll :interval "60s" "date +\"%a %d %b\"")

(defwidget bar []
  (box :class "bar" :orientation "h" :halign "fill"
    (box :class "bar-left"   :halign "start" :spacing 10
      (workspaces))
    (box :class "bar-center" :halign "center"
      (label :class "clock" :text time-poll)
      (label :class "date"  :text date-poll))
    (box :class "bar-right"  :halign "end" :spacing 10
      (systray))))

(defwidget workspaces []
  (box :class "workspaces" :orientation "h" :spacing 4
    (for ws in {[1,2,3,4,5]}
      (button :class "ws-btn" ws))))

(defwindow bar
  :monitor 0
  :geometry (geometry :x "0" :y "0" :width "100%" :height "36px" :anchor "top center")
  :stacking "fg"
  :exclusive true
  (bar))
EWWYUCK

cat > "$CONF/eww/eww.scss" <<'EWWSCSS'
* { font-family: "JetBrainsMono Nerd Font", monospace; all: unset; }

.bar {
    background: rgba(30, 30, 46, 0.88);
    border-bottom: 1px solid #313244;
    padding: 4px 16px;
    color: #cdd6f4;
}

.clock {
    font-size: 15px;
    font-weight: bold;
    color: #cba6f7;
    margin-right: 10px;
}

.date {
    font-size: 13px;
    color: #a6adc8;
}

.ws-btn {
    background: #313244;
    border-radius: 6px;
    padding: 2px 10px;
    color: #a6adc8;
    font-size: 13px;
}

.ws-btn:hover { background: #45475a; color: #cdd6f4; }
EWWSCSS

# ── Klasörler ve Sahiplik ────────────────────────────────────────
mkdir -p "$REAL_HOME/Pictures/Wallpapers"
mkdir -p "$REAL_HOME/Pictures/Screenshots"

chown -R "$REAL_USER:$REAL_USER" \
  "$CONF/hypr" "$CONF/swaync" "$CONF/rofi" \
  "$CONF/kitty" "$CONF/eww" \
  "$REAL_HOME/Pictures"

log "Tüm konfigürasyon dosyaları oluşturuldu."

# ================================================================
step "Kurulum tamamlandı!"
# ================================================================
echo ""
echo -e "${PRP}  ╔════════════════════════════════════════════════════╗${RST}"
echo -e "${PRP}  ║        Kurulum Başarıyla Tamamlandı!               ║${RST}"
echo -e "${PRP}  ╚════════════════════════════════════════════════════╝${RST}"
echo ""
echo -e "  ${GRN}✓${RST}  Wayland · Hyprland · SDDM"
echo -e "  ${GRN}✓${RST}  PipeWire · WirePlumber"
echo -e "  ${GRN}✓${RST}  dbus-broker · xdg-portal-hyprland · systemd-logind"
echo -e "  ${GRN}✓${RST}  SwayNC  (Catppuccin Mocha)"
echo -e "  ${GRN}✓${RST}  Kitty · Rofi · SWWW · Eww"
echo -e "  ${GRN}✓${RST}  Thunar · Hyprlock"
echo -e "  ${GRN}✓${RST}  Grim · Slurp · Grimshot"
echo -e "  ${GRN}✓${RST}  wl-clipboard · cliphist"
echo -e "  ${GRN}✓${RST}  JetBrainsMono Nerd Font · FiraCode"
echo -e "  ${GRN}✓${RST}  btop · Zsh · Oh-My-Zsh"
echo -e "  ${GRN}✓${RST}  Qt6 Wayland · Polkit KDE"
if [[ "$IS_VM" == false ]]; then
  echo -e "  ${GRN}✓${RST}  Liquorix Kernel"
  echo -e "  ${GRN}✓${RST}  Nvidia Proprietary Driver + DRM modeset=1"
else
  echo -e "  ${YLW}⚠${RST}   Liquorix + Nvidia → bare-metal'de otomatik kurulacak"
fi
echo ""
echo -e "  ${BLU}Kısayollar:${RST}"
echo -e "  SUPER + Return → Kitty"
echo -e "  SUPER + Space  → Rofi"
echo -e "  SUPER + E      → Thunar"
echo -e "  SUPER + L      → Hyprlock"
echo -e "  SUPER + N      → SwayNC bildirim paneli"
echo -e "  SUPER + V      → cliphist geçmişi"
echo -e "  Print          → Ekran görüntüsü (alan seç)"
echo -e "  SHIFT + Print  → Tam ekran"
echo ""
echo -e "  ${YLW}Konfigürasyonlar:${RST}  ~/.config/hypr/"
echo -e "  ${YLW}Duvar kağıtları:${RST}   ~/Pictures/Wallpapers/"
echo -e "  ${YLW}Ekran görüntüleri:${RST} ~/Pictures/Screenshots/"
echo ""
echo -e "  ${GRN}Yeniden başlat →${RST}  sudo reboot"
echo ""
