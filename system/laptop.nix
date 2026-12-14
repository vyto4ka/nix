{
  services = {
    upower.enable = true;
    fwupd.enable = true;

    # TuneD с совместимостью power-profiles-daemon (D-Bus для Caelestia, Plasma 6 и eco)
    # вместо конфликтующей связки asusd + power-profiles-daemon
    tuned = {
      enable = true;
      ppdSupport = true;
      ppdSettings = {
        main = {
          default = "balanced";
          battery_detection = true;
        };
        profiles = {
          power-saver = "powersave";
          balanced = "zenbook-balanced";
          performance = "throughput-performance";
        };
        battery = {
          balanced = "zenbook-balanced-battery";
        };
      };
      profiles = {
        zenbook-balanced = {
          main = {
            summary = "Cool and quiet balanced profile for ASUS Zenbook S 16 UM5606WA";
          };
          cpu = {
            priority = 10;
            governor = "powersave";
            energy_performance_preference = "balance_power";
            boost = 1;
          };
          acpi = {
            # quiet переводит EC ASUS UM5606WA на более низкий TDP и тихие кулеры
            platform_profile = "quiet|low-power|balanced";
          };
          sysfs = {
            # priority = 20 гарантирует применение после [cpu] (boost = 1);
            # 3.28 GHz срезает горячий буст P-ядер Zen 5 (5.16 GHz) и укладывается в предел Zen 5c (3.29 GHz),
            # а при переключении в performance TuneD автоматически восстанавливает исходный максимум
            priority = 20;
            "/sys/devices/system/cpu/cpufreq/policy*/scaling_max_freq" = 3280000;
          };
          audio = {
            timeout = 10;
          };
          video = {
            radeon_powersave = "dpm-balanced, auto";
            panel_power_savings = 0;
          };
          scsi_host = {
            alpm = "med_power_with_dipm";
          };
        };

        zenbook-balanced-battery = {
          main = {
            summary = "Balanced profile biased toward battery life for ASUS Zenbook S 16 UM5606WA";
            include = "zenbook-balanced";
          };
          video = {
            radeon_powersave = "dpm-battery, auto";
            panel_power_savings = 1;
          };
        };
      };
    };

    # Нативный лимит заряда батареи 80% через драйвер ядра asus-nb-wmi (без asusd).
    # Строго ACTION=="add" (не change): запись в charge_control_end_threshold сама порождает
    # uevent change на BAT0 и при add|change уводит udev/upowerd в бесконечный цикл (~80 Гц).
    udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="power_supply", KERNEL=="BAT0", TEST=="charge_control_end_threshold", ATTR{charge_control_end_threshold}!="80", ATTR{charge_control_end_threshold}="80"
    '';

    logind.settings.Login = {
      HandlePowerKey = "suspend";
      HandlePowerKeyLongPress = "poweroff";
      HandleLidSwitch = "suspend";
      HandleLidSwitchDocked = "ignore";
      HandleLidSwitchExternalPower = "ignore";
    };
  };

  # Немедленное применение лимита 80% при nixos-rebuild switch без ожидания события udev
  systemd.tmpfiles.rules = [
    "w- /sys/class/power_supply/BAT0/charge_control_end_threshold - - - - 80"
  ];

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings.General = {
      Experimental = true;
      FastConnectable = true;
    };
  };

  services.blueman.enable = true;
}
