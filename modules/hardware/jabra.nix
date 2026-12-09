# Jabra Speak 410 (GN Netcom, USB vendor 0x0b0e).
# The lva-jabra-speak-410 controller (~~/Projects/lva-jabra-speak-410) drives the
# LED ring / buttons over USB HID from userspace via hidapi, which needs write
# access to the raw /dev/bus/usb nodes (default: root:root 0664 → "open failed").
# Matches the udev rule documented upstream in that repo's DOCS.md.
{
  services.udev.extraRules = ''
    # Jabra Speak 410: userspace HID write access (LEDs + buttons)
    SUBSYSTEM=="usb", ATTR{idVendor}=="0b0e", MODE="0666"
  '';
}
