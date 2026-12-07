#!/usr/bin/env python3
"""Builds frontend_flutter/assets/data/maker_origin.json - the offline
"who makes this part, and where is that company from" table used by the free
origin lookup (frontend_flutter/lib/services/online_lookup.dart).

Two sources:
  * CURATED below - well-known component makers and the part-number prefixes
    that identify them. Kept deliberately conservative: a prefix is listed
    only when it is specific to that maker (ambiguous ones such as "LM",
    "TP", "HT" are left out). `chinese` = headquartered in the PRC, Hong Kong
    or Macau. Taiwan is NOT the PRC.
  * data/source/oem_landscape.tsv - the OEM worksheet (names + country),
    used for name matching only.

A maker-level match says who MAKES the part, not where this unit was made:
the app reports a Chinese maker as RED, and a non-Chinese maker only as
YELLOW (unit origin not confirmed) - never GREEN.

Run after editing:  python3 scripts/build_maker_kb.py
"""
from __future__ import annotations

import csv
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "frontend_flutter" / "assets" / "data" / "maker_origin.json"

# (maker, country, chinese, [part-number prefixes, normalised A-Z0-9], [extra name aliases])
CURATED: list[tuple[str, str, bool, list[str], list[str]]] = [
    # ---- PRC semiconductor / module makers --------------------------------
    ("GigaDevice", "China", True, ["GD32", "GD25", "GD5F", "GD55"], ["GigaDevice Semiconductor"]),
    ("WCH (Nanjing Qinheng Microelectronics)", "China", True,
     ["CH340", "CH341", "CH343", "CH344", "CH347", "CH32V", "CH32F", "CH32X", "CH552", "CH554",
      "CH559", "CH9102", "CH9329", "CH582", "CH592"], ["WCH", "Qinheng", "WinChipHead"]),
    ("Espressif Systems", "China", True, ["ESP32", "ESP8266", "ESP8285", "ESP8684"], ["Espressif"]),
    ("Artery Technology", "China", True, ["AT32F", "AT32A", "AT32L", "AT32WB"], ["Artery"]),
    ("MindMotion Microelectronics", "China", True, ["MM32"], ["MindMotion"]),
    ("Geehy Semiconductor", "China", True, ["APM32"], ["Geehy"]),
    ("Puya Semiconductor", "China", True, ["PY32", "P25Q", "P25D"], ["Puya"]),
    ("Nations Technologies", "China", True, ["N32G", "N32L", "N32WB"], ["Nationz"]),
    ("HDSC (Huada Semiconductor)", "China", True, ["HC32"], ["Huada Semiconductor", "HDSC"]),
    ("XTX Technology", "China", True, ["XT25F", "XT25Q", "XT25W"], ["XTX"]),
    ("Zbit Semiconductor", "China", True, ["ZB25VQ", "ZB25LQ", "ZB25D"], ["Zbit"]),
    ("Boya Microelectronics", "China", True, ["BY25Q", "BY25D"], ["Boya"]),
    ("SG Micro", "China", True, ["SGM"], ["SGMICRO", "SG Micro Corp"]),
    ("3PEAK", "China", True, [], ["3PEAK", "3Peak Incorporated"]),
    ("Awinic", "China", True, ["AW9523", "AW8", "AW9"], ["Awinic Technology"]),
    ("Bestechnic", "China", True, ["BES2"], ["Bestechnic"]),
    ("Actions Technology", "China", True, ["ATS28", "ATS30"], ["Actions Semi", "Actions Technology"]),
    ("Beken", "China", True, ["BK7231", "BK7238", "BK7252", "BK3431", "BK3432"], ["Beken"]),
    ("Bouffalo Lab", "China", True, ["BL602", "BL604", "BL616", "BL618", "BL702", "BL704", "BL706",
                                     "BL808"], ["Bouffalo"]),
    ("Telink Semiconductor", "China", True, ["TLSR"], ["Telink"]),
    ("Rockchip", "China", True, ["RK3", "RK808", "RK809", "RK817", "RV1106", "RV1126"],
     ["Rockchip"]),
    ("Allwinner Technology", "China", True, [], ["Allwinner"]),
    ("HiSilicon", "China", True, ["HI3516", "HI3518", "HI3519", "HI3520", "HI3559"],
     ["HiSilicon", "Huawei HiSilicon"]),
    ("Ingenic Semiconductor", "China", True, [], ["Ingenic"]),
    ("Fullhan Microelectronics", "China", True, ["FH8"], ["Fullhan"]),
    ("SigmaStar", "China", True, ["SSC33", "SSC335", "SSC337", "SSD20"], ["SigmaStar"]),
    ("Goke Microelectronics", "China", True, ["GK72"], ["Goke"]),
    ("Quectel Wireless", "China", True, ["EC25", "EC20", "EG25", "EG91", "BG95", "BG96", "BG77",
                                         "LC29H", "LC76", "L76K", "L80R", "RM500", "RM520"],
     ["Quectel"]),
    ("Fibocom", "China", True, [], ["Fibocom"]),
    ("Unicore Communications", "China", True, ["UM980", "UM982", "UM960", "UB4B0", "UM220"],
     ["Unicore"]),
    ("Allystar Technology", "China", True, ["TAU1", "HD8040"], ["Allystar"]),
    ("Ai-Thinker", "China", True, [], ["Ai-Thinker", "AiThinker"]),
    ("Hangzhou Silan", "China", True, ["SC8"], ["Silan Microelectronics"]),
    ("Chipsea Technologies", "China", True, ["CS32F", "CS32L"], ["Chipsea"]),
    ("Sino Wealth", "China", True, [], ["Sino Wealth", "SinoWealth"]),
    ("Novosense", "China", True, ["NSI8"], ["Novosense"]),
    ("Chipown", "China", True, [], ["Chipown"]),
    ("Injoinic", "China", True, ["IP53", "IP23"], ["Injoinic"]),
    ("JieJie Microelectronics", "China", True, [], ["JieJie", "JJW"]),
    ("Yangjie Technology", "China", True, [], ["Yangjie", "YJ Semiconductor"]),
    ("CR Micro (China Resources Microelectronics)", "China", True, [], ["CR Micro", "CRMICRO"]),
    ("Longsys", "China", True, [], ["Longsys", "FORESEE"]),
    ("YMTC (Yangtze Memory)", "China", True, [], ["YMTC", "Yangtze Memory"]),
    ("CXMT (ChangXin Memory)", "China", True, [], ["CXMT", "ChangXin"]),
    # ---- PRC drone / FPV brands -------------------------------------------
    ("DJI", "China", True, [], ["DJI", "SZ DJI", "Da-Jiang Innovations"]),
    ("Autel Robotics", "China", True, [], ["Autel"]),
    ("Hobbywing", "China", True, [], ["Hobbywing", "Hobby Wing"]),
    ("T-Motor", "China", True, [], ["T-Motor", "TMotor", "Tiger Motor"]),
    ("iFlight", "China", True, [], ["iFlight"]),
    ("SpeedyBee", "China", True, [], ["SpeedyBee"]),
    ("Foxeer", "China", True, [], ["Foxeer"]),
    ("RunCam", "China", True, [], ["RunCam"]),
    ("Caddx", "China", True, [], ["Caddx", "Walksnail"]),
    ("BetaFPV", "China", True, [], ["BetaFPV"]),
    ("Happymodel", "China", True, [], ["Happymodel"]),
    ("Radiomaster", "China", True, [], ["Radiomaster"]),
    ("Flywoo", "China", True, [], ["Flywoo"]),
    ("GEPRC", "China", True, [], ["GEPRC"]),
    ("Diatone", "China", True, [], ["Diatone"]),
    ("EMAX", "China", True, [], ["EMAX Model"]),
    ("SunnySky", "China", True, [], ["SunnySky"]),
    ("Holybro", "China", True, [], ["Holybro"]),
    ("Matek Systems", "China", True, [], ["Matek", "MATEKSYS"]),
    ("CUAV", "China", True, [], ["CUAV"]),
    ("Skydroid", "China", True, [], ["Skydroid"]),
    ("Siyi Technology", "China", True, [], ["SIYI"]),
    ("Tattu (Grepow)", "China", True, [], ["Tattu", "Grepow"]),
    ("HAKRC", "China", True, [], ["HAKRC"]),
    ("Foxtech", "China", True, [], ["Foxtech"]),
    ("Ascent Power", "China", True, [], ["Ascent Power"]),
    # ---- Taiwan (not PRC) ---------------------------------------------------
    ("Winbond Electronics", "Taiwan", False, ["W25Q", "W25N", "W25X", "W9825", "W9864"], ["Winbond"]),
    ("Macronix", "Taiwan", False, ["MX25", "MX66", "MX30"], ["Macronix"]),
    ("Realtek", "Taiwan", False, ["RTL8", "RTL9"], ["Realtek"]),
    ("MediaTek", "Taiwan", False, ["MT76", "MT79", "MT66", "MT62", "MT33", "MT26"], ["MediaTek"]),
    ("Nuvoton", "Taiwan", False, ["NUC1", "NUC9", "MS51", "M031", "M480"], ["Nuvoton"]),
    ("Richtek", "Taiwan", False, [], ["Richtek"]),
    ("Airoha", "Taiwan", False, ["AB15", "AG33"], ["Airoha"]),
    # ---- other non-PRC makers ---------------------------------------------
    ("STMicroelectronics", "Switzerland (Franco-Italian)", False,
     ["STM32", "STM8", "LSM6", "LSM9", "LIS3", "LPS2", "VL53", "L6470"], ["STMicro", "ST Micro"]),
    ("Microchip Technology", "USA", False,
     ["ATMEGA", "ATTINY", "ATSAM", "ATXMEGA", "PIC16", "PIC18", "PIC24", "PIC32", "DSPIC",
      "LAN87", "LAN95", "KSZ8", "KSZ9", "MCP2"], ["Microchip", "Atmel"]),
    ("Texas Instruments", "USA", False,
     ["TPS", "TMS320", "MSP430", "CC1310", "CC1352", "CC2640", "CC2652", "DRV8", "INA2", "BQ2",
      "TLV", "SN74", "SN65"], ["Texas Instruments"]),
    ("Analog Devices", "USA", False,
     ["ADXL", "ADIS", "ADIN", "ADUM", "ADM3", "LTC", "LTM", "ADP", "AD7", "AD8"],
     ["Analog Devices", "Linear Technology", "Maxim Integrated"]),
    ("NXP Semiconductors", "Netherlands", False, ["MIMXRT", "LPC1", "LPC5", "S32K", "TJA1", "PCA9"],
     ["NXP", "Freescale"]),
    ("Infineon Technologies", "Germany", False, ["XMC1", "XMC4", "TLE", "IRF", "BTS", "CY8C", "CYW"],
     ["Infineon", "Cypress Semiconductor", "International Rectifier"]),
    ("Bosch Sensortec", "Germany", False, ["BMI0", "BMI1", "BMI2", "BMI3", "BMP2", "BMP3", "BMP5",
                                           "BME2", "BME6", "BMM1", "BMX0", "BNO0"], ["Bosch Sensortec"]),
    ("TDK InvenSense", "Japan", False, ["MPU6", "MPU9", "ICM20", "ICM42", "ICM45", "IIM4", "IAM2"],
     ["InvenSense", "TDK"]),
    ("Nordic Semiconductor", "Norway", False, ["NRF51", "NRF52", "NRF53", "NRF54", "NRF91",
                                               "NRF24"], ["Nordic Semiconductor"]),
    ("Silicon Labs", "USA", False, ["EFR32", "EFM32", "EFM8", "CP210", "SI446"], ["Silicon Labs",
                                                                                 "Silicon Laboratories"]),
    ("Semtech", "USA", False, ["SX126", "SX127", "SX128", "LR11"], ["Semtech"]),
    ("u-blox", "Switzerland", False, ["NEOM8", "NEOM9", "NEOF9", "ZEDF9", "MAXM8", "MAXM10",
                                      "SAMM8", "SAMM10", "NINAB", "NINAW", "ANNAB"], ["u-blox", "ublox"]),
    ("Sony Semiconductor", "Japan", False, ["IMX"], ["Sony Semiconductor"]),
    ("Renesas Electronics", "Japan", False, ["R7FA", "R5F", "RA4M", "RA6M", "ISL"], ["Renesas"]),
    ("onsemi", "USA", False, ["NCP", "NCV", "FAN"], ["ON Semiconductor", "onsemi", "Fairchild"]),
    ("Allegro MicroSystems", "USA", False, ["ACS7", "A4988", "A3967"], ["Allegro MicroSystems"]),
    ("Murata", "Japan", False, ["LBEE", "LBAD"], ["Murata"]),
    ("Micron Technology", "USA", False, ["MT25Q", "MT29F", "MT41K", "MT40A", "MT53"], ["Micron"]),
    ("Kioxia", "Japan", False, ["TC58", "THGB"], ["Kioxia", "Toshiba Memory"]),
    ("Vishay", "USA", False, ["SI2", "SI4", "SI7"], ["Vishay"]),
    ("NVIDIA", "USA", False, [], ["NVIDIA"]),
    ("Lattice Semiconductor", "USA", False, ["LCMXO", "ICE40", "LFE5"], ["Lattice Semiconductor"]),
    ("AMD Xilinx", "USA", False, ["XC7", "XCZU", "XC6S"], ["Xilinx"]),
]

# OEM worksheet rows that must not be used (wrong or too generic to match by name).
OEM_SKIP = {"SONY", "HP", "TRIMMER", "HARRIER", "CUBE", "8 DEVICES", "REAL TECH", "TRUE RC",
            "RPI 4 MODEL B", "RPI NUAND", "NINTENDO SWITCH", "PANASONIC F2-G2"}
CHINA_TOKENS = ("CHINA", "PRC", "HONG KONG", "MACAU")


def main() -> None:
    makers: list[dict] = []
    seen: set[str] = set()
    for name, country, chinese, prefixes, aliases in CURATED:
        makers.append({"maker": name, "country": country, "chinese": chinese,
                       "prefixes": sorted(set(prefixes)), "aliases": sorted(set(aliases)),
                       "source": "curated"})
        seen.update(a.upper() for a in [name, *aliases])

    with open(ROOT / "data" / "source" / "oem_landscape.tsv", newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f, delimiter="\t"):
            oem = (row.get("oem") or "").strip()
            country = (row.get("country") or "").strip()
            if not oem or oem.upper() in OEM_SKIP or oem.upper() in seen or len(oem) < 4:
                continue
            seen.add(oem.upper())
            makers.append({"maker": oem, "country": country,
                           "chinese": any(t in country.upper() for t in CHINA_TOKENS),
                           "prefixes": [], "aliases": [], "source": "oem_landscape.tsv"})

    OUT.write_text(json.dumps({"version": 1, "makers": makers}, indent=1, ensure_ascii=False)
                   + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {len(makers)} makers, "
          f"{sum(len(m['prefixes']) for m in makers)} prefixes")


if __name__ == "__main__":
    main()
