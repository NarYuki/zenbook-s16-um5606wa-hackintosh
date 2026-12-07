/*
 * AC0._PSR calls AMD ALIB(1, ..) whenever the AC state differs from its cache.
 * ALIB uses a return value its helper A026 never produces; Windows tolerates
 * that, macOS ACPICA aborts with AE_AML_NO_RETURN_VALUE. The abort happens
 * before _PSR updates its cache, so every poll fails again and floods the log.
 *
 * config.plist renames the firmware _PSR to XPSR. Under macOS this version
 * reads the AC state from the EC and skips the ALIB / ATIF notifications.
 */
DefinitionBlock ("", "SSDT", 2, "ZBS16", "ACPSR", 0x00001000)
{
    External (_SB_.PCI0.SBRG.EC0_.AC0_, DeviceObj)
    External (_SB_.PCI0.SBRG.EC0_.AC0_.XPSR, MethodObj)
    External (_SB_.PCI0.SBRG.EC0_.ACPS, MethodObj)
    External (_SB_.ACPF, FieldUnitObj)

    Scope (\_SB.PCI0.SBRG.EC0.AC0)
    {
        Method (_PSR, 0, NotSerialized)
        {
            If (_OSI ("Darwin"))
            {
                \_SB.ACPF = \_SB.PCI0.SBRG.EC0.ACPS ()
                Return (\_SB.ACPF)
            }

            Return (XPSR ())
        }
    }
}
