/*
 * Zenbook S 16 UM5606WA: firmware declares CPUs as ACPI0007 Devices
 * (\_SB.PLTF.C000..C017, _UID 0..23). macOS needs Processor objects.
 */
DefinitionBlock ("", "SSDT", 2, "ZBS16", "PLUGALT", 0x00001000)
{
    Scope (\_SB)
    {
        Processor (CP00, 0x00, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x00)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP01, 0x01, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x01)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP02, 0x02, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x02)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP03, 0x03, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x03)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP04, 0x04, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x04)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP05, 0x05, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x05)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP06, 0x06, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x06)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP07, 0x07, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x07)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP08, 0x08, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x08)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP09, 0x09, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x09)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP0A, 0x0A, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x0A)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP0B, 0x0B, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x0B)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP0C, 0x0C, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x0C)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP0D, 0x0D, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x0D)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP0E, 0x0E, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x0E)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP0F, 0x0F, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x0F)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP10, 0x10, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x10)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP11, 0x11, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x11)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP12, 0x12, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x12)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP13, 0x13, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x13)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP14, 0x14, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x14)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP15, 0x15, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x15)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP16, 0x16, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x16)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
        Processor (CP17, 0x17, 0x00000810, 0x06)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, 0x17)
            Method (_STA, 0, NotSerialized) { If (_OSI ("Darwin")) { Return (0x0F) } Return (Zero) }
        }
    }
}
