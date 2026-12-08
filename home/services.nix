{
  # Запускает nm-applet с флагом --indicator (StatusNotifierItem) для трея Quickshell/Caelestia
  # и встроенного окна SSO / паролей Cisco AnyConnect
  xsession.preferStatusNotifierItems = true;

  services = {
    blueman-applet.enable = true;
    hyprpolkitagent.enable = true;
    network-manager-applet.enable = true;
    kdeconnect = {
      enable = true;
      indicator = true;
    };
  };

  # Перезапускаем hyprpolkitagent при сбое (в модуле Home Manager нет Restart=)
  # и ограничиваем его сессией Hyprland, чтобы не конфликтовать с polkit-kde-agent в Plasma 6
  systemd.user.services.hyprpolkitagent = {
    Unit.ConditionEnvironment = "HYPRLAND_INSTANCE_SIGNATURE";
    Service = {
      Restart = "on-failure";
      RestartSec = 1;
    };
  };
}
