/*
 * Intel ACPI Component Architecture
 * AML/ASL+ Disassembler version 20251212 (64-bit version)
 * Copyright (c) 2000 - 2025 Intel Corporation
 * 
 * Disassembling to symbolic ASL+ operators
 *
 * Disassembly of SSDT-74-CPMDFIG5.aml
 *
 * Original Table Header:
 *     Signature        "SSDT"
 *     Length           0x00000788 (1928)
 *     Revision         0x02
 *     Checksum         0xF1
 *     OEM ID           "AMD"
 *     OEM Table ID     "CPMDFIG5"
 *     OEM Revision     0x00000001 (1)
 *     Compiler ID      "INTL"
 *     Compiler Version 0x20230331 (539165489)
 */
DefinitionBlock ("", "SSDT", 2, "AMD", "CPMDFIG5", 0x00000001)
{
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN0, MethodObj)    // 0 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN1, MethodObj)    // 1 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN2, MethodObj)    // 2 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN3, MethodObj)    // 2 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN4, MethodObj)    // 1 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN5, MethodObj)    // 0 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN6, MethodObj)    // 0 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN7, MethodObj)    // 1 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFN8, MethodObj)    // 0 Arguments
    External (_SB_.PCI0.PB2_.SWUS.SWDS.VGA_.AFNC, MethodObj)    // 2 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN0, MethodObj)    // 0 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN1, MethodObj)    // 1 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN2, MethodObj)    // 2 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN3, MethodObj)    // 2 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN4, MethodObj)    // 1 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN5, MethodObj)    // 0 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN6, MethodObj)    // 0 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN7, MethodObj)    // 1 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFN8, MethodObj)    // 0 Arguments
    External (_SB_.PCI0.PB2_.VGA_.AFNC, MethodObj)    // 2 Arguments

    Method (AFN0, 0, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN0))
        {
            \_SB.PCI0.PB2.VGA.AFN0 ()
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN0))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN0 ()
        }
    }

    Method (AFN1, 1, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN1))
        {
            \_SB.PCI0.PB2.VGA.AFN1 (Arg0)
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN1))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN1 (Arg0)
        }
    }

    Method (AFN2, 2, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN2))
        {
            \_SB.PCI0.PB2.VGA.AFN2 (Arg0, Arg1)
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN2))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN2 (Arg0, Arg1)
        }
    }

    Method (AFN3, 2, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN3))
        {
            \_SB.PCI0.PB2.VGA.AFN3 (Arg0, Arg1)
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN3))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN3 (Arg0, Arg1)
        }
    }

    Method (AFN4, 1, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN4))
        {
            \_SB.PCI0.PB2.VGA.AFN4 (Arg0)
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN4))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN4 (Arg0)
        }
    }

    Method (AFN5, 0, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN5))
        {
            \_SB.PCI0.PB2.VGA.AFN5 ()
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN5))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN5 ()
        }
    }

    Method (AFN6, 0, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN6))
        {
            \_SB.PCI0.PB2.VGA.AFN6 ()
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN6))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN6 ()
        }
    }

    Method (AFN7, 1, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN7))
        {
            \_SB.PCI0.PB2.VGA.AFN7 (Arg0)
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN7))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN7 (Arg0)
        }
    }

    Method (AFN8, 0, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFN8))
        {
            \_SB.PCI0.PB2.VGA.AFN8 ()
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN8))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFN8 ()
        }
    }

    Method (AFNC, 2, Serialized)
    {
        If (CondRefOf (\_SB.PCI0.PB2.VGA.AFNC))
        {
            \_SB.PCI0.PB2.VGA.AFNC (Arg0, Arg1)
        }

        If (CondRefOf (\_SB.PCI0.PB2.SWUS.SWDS.VGA.AFNC))
        {
            \_SB.PCI0.PB2.SWUS.SWDS.VGA.AFNC (Arg0, Arg1)
        }
    }
}

