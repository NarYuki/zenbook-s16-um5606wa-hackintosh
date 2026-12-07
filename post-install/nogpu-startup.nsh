@echo -off
# Zenbook S16 UM5606WA - OpenCore picker entry "No GPU (switch config + reboot)" (config-gpu.plist only).
# Installed by tools/make-efi.py as EFI/OC/Tools/NoGpu/startup.nsh next to its own copy of OpenShell.
# OpenShell sets %homefilesystem% to the ESP it was launched from (RealPath=true), so only that ESP is changed.
# Copies config-nogpu.plist over config.plist (the old one is kept as config-prev.plist), then reboots.
# Press Esc during the shell's startup countdown to get a plain shell and change nothing.
if not exist %homefilesystem%\EFI\OC\config-nogpu.plist then
  echo "No GPU: config-nogpu.plist not found on the OpenCore disk. Nothing changed."
  goto END
endif
cp -q %homefilesystem%\EFI\OC\config.plist %homefilesystem%\EFI\OC\config-prev.plist
cp -q %homefilesystem%\EFI\OC\config-nogpu.plist %homefilesystem%\EFI\OC\config.plist
echo "No GPU: %homefilesystem% now boots config-nogpu.plist (previous config: config-prev.plist)."
echo "Rebooting in 5 seconds..."
stall 5000000
reset
:END
