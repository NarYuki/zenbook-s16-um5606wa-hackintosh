/*
 * Intel ACPI Component Architecture
 * AML/ASL+ Disassembler version 20251212 (64-bit version)
 * Copyright (c) 2000 - 2025 Intel Corporation
 * 
 * Disassembling to symbolic ASL+ operators
 *
 * Disassembly of SSDT-32-MPMS.aml
 *
 * Original Table Header:
 *     Signature        "SSDT"
 *     Length           0x00000C70 (3184)
 *     Revision         0x02
 *     Checksum         0x53
 *     OEM ID           "AMD"
 *     OEM Table ID     "MPMS"
 *     OEM Revision     0x00000001 (1)
 *     Compiler ID      "INTL"
 *     Compiler Version 0x20230331 (539165489)
 */
DefinitionBlock ("", "SSDT", 2, "AMD", "MPMS", 0x00000001)
{
    External (_SB_.MPM0, DeviceObj)
    External (_SB_.PCI0.LPC0.EC0_.DIEH, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.DIEL, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.GPO7, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.GPOA, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.TS1H, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.TS1L, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.TS2H, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.TS2L, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.TSRH, IntObj)
    External (_SB_.PCI0.LPC0.EC0_.TSRL, IntObj)
    External (M011, MethodObj)    // 4 Arguments
    External (M012, MethodObj)    // 5 Arguments
    External (M037, DeviceObj)
    External (M046, IntObj)
    External (M047, IntObj)
    External (M050, DeviceObj)
    External (M051, DeviceObj)
    External (M052, DeviceObj)
    External (M053, DeviceObj)
    External (M054, DeviceObj)
    External (M055, DeviceObj)
    External (M056, DeviceObj)
    External (M057, DeviceObj)
    External (M058, DeviceObj)
    External (M059, DeviceObj)
    External (M062, DeviceObj)
    External (M068, DeviceObj)
    External (M069, DeviceObj)
    External (M070, DeviceObj)
    External (M071, DeviceObj)
    External (M072, DeviceObj)
    External (M074, DeviceObj)
    External (M075, DeviceObj)
    External (M076, DeviceObj)
    External (M077, DeviceObj)
    External (M078, DeviceObj)
    External (M079, DeviceObj)
    External (M080, DeviceObj)
    External (M081, DeviceObj)
    External (M082, FieldUnitObj)
    External (M083, FieldUnitObj)
    External (M084, FieldUnitObj)
    External (M085, FieldUnitObj)
    External (M086, FieldUnitObj)
    External (M087, FieldUnitObj)
    External (M088, FieldUnitObj)
    External (M089, FieldUnitObj)
    External (M090, FieldUnitObj)
    External (M091, FieldUnitObj)
    External (M092, FieldUnitObj)
    External (M093, FieldUnitObj)
    External (M094, FieldUnitObj)
    External (M095, FieldUnitObj)
    External (M096, FieldUnitObj)
    External (M097, FieldUnitObj)
    External (M098, FieldUnitObj)
    External (M099, FieldUnitObj)
    External (M100, FieldUnitObj)
    External (M101, FieldUnitObj)
    External (M102, FieldUnitObj)
    External (M103, FieldUnitObj)
    External (M104, FieldUnitObj)
    External (M105, FieldUnitObj)
    External (M106, FieldUnitObj)
    External (M107, FieldUnitObj)
    External (M108, FieldUnitObj)
    External (M109, FieldUnitObj)
    External (M110, FieldUnitObj)
    External (M115, BuffObj)
    External (M116, BuffFieldObj)
    External (M117, BuffFieldObj)
    External (M118, BuffFieldObj)
    External (M119, BuffFieldObj)
    External (M120, BuffFieldObj)
    External (M122, FieldUnitObj)
    External (M127, DeviceObj)
    External (M128, FieldUnitObj)
    External (M131, FieldUnitObj)
    External (M132, FieldUnitObj)
    External (M133, FieldUnitObj)
    External (M134, FieldUnitObj)
    External (M135, FieldUnitObj)
    External (M136, FieldUnitObj)
    External (M220, FieldUnitObj)
    External (M221, FieldUnitObj)
    External (M226, FieldUnitObj)
    External (M227, DeviceObj)
    External (M229, FieldUnitObj)
    External (M231, FieldUnitObj)
    External (M233, FieldUnitObj)
    External (M235, FieldUnitObj)
    External (M23A, FieldUnitObj)
    External (M251, FieldUnitObj)
    External (M280, FieldUnitObj)
    External (M290, FieldUnitObj)
    External (M29A, FieldUnitObj)
    External (M310, FieldUnitObj)
    External (M31C, FieldUnitObj)
    External (M320, FieldUnitObj)
    External (M321, FieldUnitObj)
    External (M322, FieldUnitObj)
    External (M323, FieldUnitObj)
    External (M324, FieldUnitObj)
    External (M325, FieldUnitObj)
    External (M326, FieldUnitObj)
    External (M327, FieldUnitObj)
    External (M328, FieldUnitObj)
    External (M329, DeviceObj)
    External (M32A, DeviceObj)
    External (M32B, DeviceObj)
    External (M32C, DeviceObj)
    External (M330, DeviceObj)
    External (M331, FieldUnitObj)
    External (M378, FieldUnitObj)
    External (M379, FieldUnitObj)
    External (M380, FieldUnitObj)
    External (M381, FieldUnitObj)
    External (M382, FieldUnitObj)
    External (M383, FieldUnitObj)
    External (M384, FieldUnitObj)
    External (M385, FieldUnitObj)
    External (M386, FieldUnitObj)
    External (M387, FieldUnitObj)
    External (M388, FieldUnitObj)
    External (M389, FieldUnitObj)
    External (M390, FieldUnitObj)
    External (M391, FieldUnitObj)
    External (M392, FieldUnitObj)
    External (M404, BuffObj)
    External (M408, MutexObj)
    External (M409, MethodObj)    // 3 Arguments
    External (M414, FieldUnitObj)
    External (M444, FieldUnitObj)
    External (M449, FieldUnitObj)
    External (M453, FieldUnitObj)
    External (M454, FieldUnitObj)
    External (M455, FieldUnitObj)
    External (M456, FieldUnitObj)
    External (M457, FieldUnitObj)
    External (M460, MethodObj)    // 7 Arguments
    External (M4C0, FieldUnitObj)
    External (M4F0, FieldUnitObj)
    External (M610, FieldUnitObj)
    External (M620, FieldUnitObj)
    External (M631, FieldUnitObj)
    External (M652, FieldUnitObj)

    Scope (\_SB.MPM0)
    {
        Name (SENS, Package (0x28)
        {
            Zero, 
            "0", 
            Zero, 
            0x02, 
            "TBD", 
            0x41, 
            One, 
            0x0A, 
            "TBD", 
            One, 
            One, 
            One, 
            Zero, 
            Zero, 
            Zero, 
            Zero, 
            Zero, 
            Zero, 
            Zero, 
            One, 
            One, 
            One, 
            Zero, 
            0x28, 
            Zero, 
            0x50, 
            Zero, 
            0x78, 
            Zero, 
            0x3F, 
            Zero, 
            Zero, 
            "TBD", 
            "TBD", 
            "TBD", 
            Zero, 
            Zero, 
            0x0BB8, 
            Zero, 
            Zero
        })
        Name (MMPB, 0xFFFFFFFF)
        Method (_DSM, 4, Serialized)  // _DSM: Device-Specific Method
        {
            If ((Arg0 == ToUUID ("eaf0f0c0-3286-432c-b74d-da0a7b98eb8f") /* Unknown UUID */))
            {
                Switch (ToInteger (Arg2))
                {
                    Case (Zero)
                    {
                        Return (Buffer (One)
                        {
                             0x03                                             // .
                        })
                    }
                    Case (One)
                    {
                        Switch (ToInteger (Arg3))
                        {
                            Case (Zero)
                            {
                                Return (0x06)
                            }
                            Case (One)
                            {
                                SENS [Zero] = Zero
                                SENS [One] = "Internel APU temperature"
                                SENS [0x03] = 0x02
                                Local0 = \_SB.PCI0.LPC0.EC0.DIEL /* External reference */
                                Local1 = \_SB.PCI0.LPC0.EC0.DIEH /* External reference */
                                Local2 = ((Local1 << 0x08) | Local0)
                                SENS [0x0C] = Local2
                                M460 ("sensor 0 temperature data  = 0x%X\n", Local2, Zero, Zero, Zero, Zero, Zero)
                                SENS [0x02] = SizeOf (SENS)
                                M460 ("SENS length = 0x%X\n", SizeOf (SENS), Zero, Zero, Zero, Zero, Zero)
                                Return (SENS) /* \_SB_.MPM0.SENS */
                            }
                            Case (0x02)
                            {
                                SENS [Zero] = One
                                SENS [One] = "Charger temperature"
                                SENS [0x03] = 0x02
                                Local0 = \_SB.PCI0.LPC0.EC0.TSRL /* External reference */
                                Local1 = \_SB.PCI0.LPC0.EC0.TSRH /* External reference */
                                Local2 = ((Local1 << 0x08) | Local0)
                                SENS [0x0C] = Local2
                                M460 ("sensor 1 temperature data  = 0x%X\n", Local2, Zero, Zero, Zero, Zero, Zero)
                                SENS [0x02] = SizeOf (SENS)
                                M460 ("SENS length = 0x%X\n", SizeOf (SENS), Zero, Zero, Zero, Zero, Zero)
                                Return (SENS) /* \_SB_.MPM0.SENS */
                            }
                            Case (0x03)
                            {
                                SENS [Zero] = 0x02
                                SENS [One] = "APU External temperature"
                                SENS [0x03] = 0x02
                                Local0 = \_SB.PCI0.LPC0.EC0.TS1L /* External reference */
                                Local1 = \_SB.PCI0.LPC0.EC0.TS1H /* External reference */
                                Local2 = ((Local1 << 0x08) | Local0)
                                SENS [0x0C] = Local2
                                M460 ("sensor 2 temperature data  = 0x%X\n", Local2, Zero, Zero, Zero, Zero, Zero)
                                SENS [0x02] = SizeOf (SENS)
                                M460 ("SENS length = 0x%X\n", SizeOf (SENS), Zero, Zero, Zero, Zero, Zero)
                                Return (SENS) /* \_SB_.MPM0.SENS */
                            }
                            Case (0x04)
                            {
                                SENS [Zero] = 0x03
                                SENS [One] = "IO temperature"
                                SENS [0x03] = 0x02
                                Local0 = \_SB.PCI0.LPC0.EC0.TS2L /* External reference */
                                Local1 = \_SB.PCI0.LPC0.EC0.TS2H /* External reference */
                                Local2 = ((Local1 << 0x08) | Local0)
                                SENS [0x0C] = Local2
                                M460 ("sensor 3 temperature data  = 0x%X\n", Local2, Zero, Zero, Zero, Zero, Zero)
                                SENS [0x02] = SizeOf (SENS)
                                M460 ("SENS length = 0x%X\n", SizeOf (SENS), Zero, Zero, Zero, Zero, Zero)
                                Return (SENS) /* \_SB_.MPM0.SENS */
                            }
                            Case (0x05)
                            {
                                SENS [Zero] = 0x04
                                SENS [One] = "DDR external temperature"
                                SENS [0x03] = 0x02
                                Local0 = \_SB.PCI0.LPC0.EC0.GPOA /* External reference */
                                Local1 = (Local0 | One)
                                \_SB.PCI0.LPC0.EC0.GPOA = Local1
                                Local2 = M409 (Zero, 0x4D, 0x29)
                                Local3 = M409 (Zero, 0x4D, Zero)
                                Local4 = ((Local3 << 0x08) | Local2)
                                SENS [0x0C] = Local4
                                M460 ("sensor 4 temperature data low byte = 0x%X\n", Local4, Zero, Zero, Zero, Zero, Zero)
                                \_SB.PCI0.LPC0.EC0.GPOA = Local0
                                SENS [0x02] = SizeOf (SENS)
                                M460 ("SENS length = 0x%X\n", SizeOf (SENS), Zero, Zero, Zero, Zero, Zero)
                                Local5 = M409 (Zero, 0x4D, 0x21)
                                SENS [0x16] = Local5
                                M460 ("sensor 4 Hysteresis data = 0x%X\n", Local5, Zero, Zero, Zero, Zero, Zero)
                                Return (SENS) /* \_SB_.MPM0.SENS */
                            }
                            Case (0x06)
                            {
                                SENS [Zero] = 0x05
                                SENS [One] = "Chassis Fan information"
                                SENS [0x03] = 0x05
                                Local0 = M011 (0xFED80400, 0x66, Zero, 0x08)
                                Local1 = Zero
                                Local1 = (Local0 | One)
                                M012 (0xFED80400, 0x66, Zero, 0x08, Local1)
                                Local2 = M011 (0xFED80400, 0x69, Zero, 0x08)
                                Local2 >>= One
                                Local3 = M011 (0xFED80400, 0x6A, Zero, 0x08)
                                Local2 |= Local3 <<= 0x08
                                SENS [0x24] = Local2
                                M460 ("sensor 5 fanspeed = 0x%X\n", Local2, Zero, Zero, Zero, Zero, Zero)
                                M012 (0xFED80400, 0x66, Zero, 0x08, Local0)
                                SENS [0x02] = SizeOf (SENS)
                                M460 ("SENS length = 0x%X\n", SizeOf (SENS), Zero, Zero, Zero, Zero, Zero)
                                SENS [0x26] = 0x02
                                Return (SENS) /* \_SB_.MPM0.SENS */
                            }

                        }
                    }
                    Default
                    {
                        Return (Buffer (One)
                        {
                             0x00                                             // .
                        })
                    }

                }
            }

            Return (Buffer (One)
            {
                 0x00                                             // .
            })
        }
    }
}

