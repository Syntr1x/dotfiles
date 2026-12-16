#!/bin/bash
set -euo pipefail

install_Yay() {
  if command -v yay &>/dev/null; then
    return 0
  fi
  echo "Installing yay..."
  sudo pacman -S --needed --noconfirm base-devel git
  rm -rf /tmp/yay
  git clone https://aur.archlinux.org/yay.git /tmp/yay
  (cd /tmp/yay && makepkg -si --noconfirm)
  rm -rf /tmp/yay
}

install_pacman_packages() {
  local REQUIRED_PKGS=("hyprland" "nano" "ghostty" "hyprpaper" "dolphin" "ark" "fastfetch" "btop" "networkmanager" "sddm" "pipewire" "pipewire-audio" "pipewire-alsa" "pipewire-pulse" "pipewire-libcamera" "wireplumber" "alsa-utils" "alsa-card-profiles" "sof-firmware" "rtkit" "quickshell" "flatpak" "libnotify" "kitty" "wget" "reflector" "dunst" "ttf-nerd-fonts-symbols" "ttf-firacode-nerd" "ttf-jetbrains-mono-nerd" "ttf-jetbrains-mono" "ttf-font-awesome" "inter-font" "redhat-fonts" "python" "brightnessctl" "playerctl")
  sudo pacman -Syu --needed --noconfirm "${REQUIRED_PKGS[@]}"
}

install_yay_packages() {
  local AUR_PKGS=("wlogout" "vesktop" "pwvucontrol" "phinger-cursors" "sddm-silent-theme")
  yay -S --needed --noconfirm "${AUR_PKGS[@]}"
}

copy_configs() {
  local tempconf="$HOME/tempconf"
  rm -rf "$tempconf"
  git clone https://github.com/Syntr1x/dotfiles "$tempconf"

  sudo mkdir -p /usr/share/ghostty/themes
  sudo mkdir -p /usr/share/sddm/themes/silent/configs
  sudo mkdir -p /usr/share/sddm/themes/silent/backgrounds

  sudo cp "$tempconf"/Ghostty-themes/* /usr/share/ghostty/themes/
  cp "$tempconf/.bashrc" "$HOME/"
  sudo cp "$tempconf/themeselector.desktop" /usr/share/applications/
  sudo cp "$tempconf/zen-browser.desktop" /usr/share/applications/
  sudo sed -i "s|/home/\$USER|$HOME|g" /usr/share/applications/zen-browser.desktop
  sudo cp "$tempconf/defaultsyn.conf" /usr/share/sddm/themes/silent/configs/
  sudo cp "$tempconf"/hypr/Wallpapers/* /usr/share/sddm/themes/silent/backgrounds/
  sudo chown -R "$USER":"$USER" /usr/share/sddm/themes/silent/configs/

  # Remove non-config repo files before copying into ~/.config (without dotglob, so .git/.gitignore/.bashrc are skipped).
  rm -rf "$tempconf"/{install.sh,README.md,LICENSE,Ghostty-themes,themeselector.desktop,zen-browser.desktop,defaultsyn.conf}
  mkdir -p "$HOME/.config"
  cp -r "$tempconf"/* "$HOME/.config/"
  find "$HOME/.config"/{hypr,quickshell} -type f -name "*.sh" -exec chmod +x {} + 2>/dev/null || true
}

enable_network_manager() {
  sudo systemctl enable --now NetworkManager
}

silent_sddm() {
  if [ ! -d "/usr/share/sddm/themes/silent" ]; then
    echo "ERROR: sddm-silent-theme not found at /usr/share/sddm/themes/silent"
    exit 1
  fi

  sudo sed -i '/^ConfigFile=configs\/default.conf/{s/^/# /;i ConfigFile=configs/defaultsyn.conf
}' /usr/share/sddm/themes/silent/metadata.desktop

  sudo mkdir -p /etc/sddm.conf.d
  sudo tee /etc/sddm.conf.d/silent.conf > /dev/null << 'EOF'
[General]
InputMethod=qtvirtualkeyboard
GreeterEnvironment=QML2_IMPORT_PATH=/usr/share/sddm/themes/silent/components/,QT_IM_MODULE=qtvirtualkeyboard

[Theme]
Current=silent
EOF
}

enable_sddm() {
  sudo systemctl enable sddm
}

enable_pipewire() {
  if systemctl --user status &>/dev/null; then
    systemctl --user enable --now pipewire.socket pipewire.service wireplumber.service pipewire-pulse.socket pipewire-pulse.service
    systemctl --user restart pipewire pipewire-pulse wireplumber
  else
    systemctl --user enable pipewire.socket pipewire.service wireplumber.service pipewire-pulse.socket pipewire-pulse.service || true
  fi
}

install_Zen() {
  wget -O /tmp/zen.tar.xz https://github.com/zen-browser/desktop/releases/latest/download/zen.linux-x86_64.tar.xz
  mkdir -p "$HOME/zen-browser"
  tar -xf /tmp/zen.tar.xz -C "$HOME/zen-browser"
  grep -qxF "export PATH=\$PATH:$HOME/zen-browser/zen" "$HOME/.bashrc" || \
    echo "export PATH=\$PATH:$HOME/zen-browser/zen" >> "$HOME/.bashrc"
  rm -f /tmp/zen.tar.xz
}

reflector_mirrorlist() {
  read -r -p "Update mirrorlist with reflector? (y/n): " c
  if [[ "$c" =~ ^[yY]$ ]]; then
    read -r -p "Enter country code (e.g. DE): " cc
    if [[ -n "$cc" ]]; then
      command -v reflector &>/dev/null || sudo pacman -Syu --needed --noconfirm reflector
      sudo reflector -p https --sort rate -c "$cc" --verbose --save /etc/pacman.d/mirrorlist
    else
      echo "No country code entered, skipping reflector."
    fi
  fi
}

# Main script
if [ "$(id -u)" -eq 0 ]; then echo "Do not run as root. Use sudo when prompted."; exit 1; fi

reflector_mirrorlist
install_Yay
install_pacman_packages
install_yay_packages
copy_configs
silent_sddm
enable_network_manager
enable_sddm
enable_pipewire
install_Zen

# Stale pre-quickshell configs (upgrade installs): back up, don't nuke.
bk="$HOME/.config/backup-pre-quickshell-$(date +%Y%m%d-%H%M%S)"
for d in waybar rofi; do
  if [ -d "$HOME/.config/$d" ]; then
    mkdir -p "$bk" && mv "$HOME/.config/$d" "$bk/" && echo "Backed up old $d to $bk"
  fi
done

echo "Cleaning up..."
rm -rf "$HOME/hyprconf.syn" "$HOME/tempconf"

if [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]; then
  echo "Running theme selection script..."
  qs -p "$HOME/.config/quickshell/themeselector/shell.qml" || true
else
  echo "No graphical session detected; skipping theme selector (run Theme-selector after logging in)."
fi

echo "Installation complete. Please reboot to start SDDM and your new session."
