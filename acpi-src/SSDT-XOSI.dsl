/*
 * Make the firmware treat macOS like Windows 10+ (OSTB/TPOS/TSOS = 0x70).
 * Requires the _OSI -> XOSI rename in config.plist.
 */
DefinitionBlock ("", "SSDT", 2, "ZBS16", "XOSI", 0x00001000)
{
    Method (XOSI, 1, NotSerialized)
    {
        If (_OSI ("Darwin"))
        {
            Local0 = Package ()
            {
                "Windows 2001", "Windows 2001.1", "Windows 2001 SP1", "Windows 2001 SP2",
                "Windows 2001 SP3", "Windows 2006", "Windows 2006 SP1", "Windows 2009",
                "Windows 2012", "Windows 2013", "Windows 2015", "Windows 2016",
                "Windows 2017", "Windows 2017.2", "Windows 2018", "Windows 2018.2",
                "Windows 2019", "Windows 2020", "Windows 2021", "Windows 2022"
            }
            Return ((Ones != Match (Local0, MEQ, Arg0, MTR, Zero, Zero)))
        }
        Return (_OSI (Arg0))
    }
}
