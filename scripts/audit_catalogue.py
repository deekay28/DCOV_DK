import json, re, collections
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.utils import get_column_letter
S=json.load(open('/home/user/DCOV_DK/data/components_seed.json'))
N=lambda s: re.sub(r'[^A-Z0-9]','',(s or '').upper())
ST=('STMicroelectronics','Switzerland (Geneva); French-Italian company','NO',
    'Designed by STMicroelectronics (not a Chinese company). ST packages and tests chips in several plants, including Shenzhen (China), Calamba (Philippines), Muar (Malaysia) and Bouskoura (Morocco). So the SAME part number can be China-assembled on one board and not on another. The country is printed on the package as a code (e.g. CHN, PHL, MYS, MAR).')
CHIPS=[ # (normalised prefix, maker, maker HQ, maker Chinese?, note, my confidence)
 ('STM32',)+ST+('High',),
 ('ADIN1300','Analog Devices','USA','NO','US company; Ethernet PHY. Assembly site can vary; the teardown found a China-assembled unit.','High'),
 ('ESP32','Espressif Systems','China (Shanghai)','YES','Chinese company. Chinese by maker, whatever the package.','High'),
 ('YT8531','Motorcomm (Suzhou Yutai Microelectronics)','China (Suzhou)','YES','Chinese Ethernet PHY maker.','Medium'),
 ('FEMDRM','FORESEE (Longsys)','China (Shenzhen)','YES','FORESEE is the memory brand of Longsys, Shenzhen.','High'),
 ('AT7456','Chinese MAX7456-compatible OSD chip (maker to confirm)','China (to confirm)','YES?','Clone of the Maxim MAX7456 video-overlay chip, sold for FPV boards. Maker not confirmed here.','Low'),
 ('MT28XS002','Heling Electronics (per your teardown)','China (to confirm)','YES?','Ethernet pulse transformer; your teardown says Made in China. Maker HQ not confirmed here.','Low'),
 ('H4801G','Pulse transformer (your teardown names "E-Netter")','Not confirmed','?','Maker not confirmed; the teardown gave no country; only the watchlist says Chinese.','Low'),
 ('H3LB042BA','Allwinner Technology (H3 = Allwinner H3 SoC)','China (Zhuhai)','YES','Allwinner is a Chinese chip company. Note: your sheet calls it "volatile memory"; H3 is a processor (SoC). Marking to re-check.','Medium'),
 ('MS1224','MacroSilicon','China','YES','Chinese video-interface chip maker (MS2109/MS1224 family).','Medium'),
 ('ST3268','Shenzhen STCOMM','China (Shenzhen)','YES','Chinese Ethernet switch controller maker.','Medium'),
 ('RTL8','Realtek Semiconductor','Taiwan','NO','Taiwanese company (Taiwan is not the PRC). Assembly site can vary.','High'),
 ('SDINBDG4','SanDisk / Western Digital (iNAND)','USA','NO','US company; flash assembled in several countries incl. Malaysia and China.','High'),
 ('11850012','SanDisk / Western Digital','USA','NO','US company; your teardown found this unit COO China.','Medium'),
 ('M2516KLE','MediaTek (per your teardown)','Taiwan','NO','MediaTek is Taiwanese. Part number not recognised; re-check the marking. Teardown says COO China.','Low'),
 ('TC58NYG0','Kioxia (ex-Toshiba Memory)','Japan','NO','Japanese company.','High'),
 ('CIRRUS42L51','Cirrus Logic','USA','NO','US company.','High'),
 ('EFR32','Silicon Labs','USA','NO','US company.','High'),
 ('ATMEGA','Microchip (Atmel)','USA','NO','US company.','High'),('ATSAM','Microchip (Atmel)','USA','NO','US company.','High'),
 ('XC7Z','AMD Xilinx','USA','NO','US company.','High'),('ADF4350','Analog Devices','USA','NO','US company.','High'),
 ('MX25L','Macronix','Taiwan','NO','Taiwanese company.','High'),('LPC43','NXP Semiconductors','Netherlands','NO','Dutch company (sheet says Taiwan = assembly site).','High'),
 ('MAX2837','Maxim Integrated (Analog Devices)','USA','NO','US company.','High'),('SI5351','Silicon Labs','USA','NO','US company.','High'),
 ('BCM2711','Broadcom','USA','NO','US company.','High'),('VL805','VIA Labs','Taiwan','NO','Taiwanese company.','High'),
 ('EN25Q','Eon Silicon Solution','Taiwan','NO','Taiwanese company.','High'),('MP1584','Monolithic Power Systems','USA','NO','US company.','High'),
 ('INA169','Texas Instruments','USA','NO','TI part (sheet says Linear Technology).','Medium'),('B340A','Diodes Inc.','USA (sheet: Taiwan)','NO','US company with Taiwan operations.','High'),
]
BAD={ 'STM32F26830':'Not a valid STM32 part number - probably a misread. Re-read the chip.',
      'STM32F412Z6T6':'Not a valid STM32 part number - probably STM32F412ZGT6 (G read as 6). Re-read.',
      'STM32F722':'Incomplete part number (family only).',
      'STM32G4A1KCU6':'Check the marking: the STM32G4A1 family is sold as ...KEU6 (your other sheet says KEU6).',
      'RTL8119L':'Part number not recognised as a Realtek product - re-check the marking.',
      'STM32G4A1':'Incomplete part number (family only).','STM32F412':'Incomplete part number (family only).',
      'STM32PARTIALMARKING':'Partial marking only.'}
OEM={ 'SONY':('Sony','Japan','NO','Sony is Japanese; the sheet country "China" is where the controller is made (COO), not the maker.','High','COO-DEPENDENT'),
      'CUBEPILOTGLOBALPVTLTD':('CubePilot','Australia (company); production partner to confirm','NO','Sheet says Taiwan. CubePilot is an Australian company; confirm the factory country of your units.','Medium',None),
      'CUBE':('CubePilot','Australia (company); production partner to confirm','NO','Sheet says Taiwan/Australia. Confirm the factory country of your units.','Medium',None),
      'TAMRON':('Tamron','Japan','NO','Tamron is Japanese; sheet says India (probably the supplier).','High',None),
      'UBLOX':('u-blox','Switzerland','NO','Swiss company; "Australia" in the sheet is not its home.','High',None),
      'SCORPIANSYS':('Scorpion Power System (to confirm)','Hong Kong? (to confirm)','?','Sheet says Taiwan. Scorpion Power System is believed to be Hong Kong-based - if so, it counts as Chinese under policy.json (Hong Kong is listed as a Chinese territory). Confirm.','Low','REVIEW'),
      'HOBBYWING':('Hobbywing','China (Shenzhen)','YES','Correct: Chinese company.','High',None),
      'HAKRC':('HAKRC','China (Shenzhen)','YES','Correct: Chinese company.','High',None),
      'FOXTECH':('Foxtech','China (Huizhou)','YES','Correct: Chinese company.','High',None),
      'ASCENTPOWER':('Ascent Power','China (per sheet)','YES?','Not independently confirmed here; sheet says China.','Low',None)}
def maker_of(key):
    for row in CHIPS:
        if key.startswith(row[0]): return row
    return None
out=[]
for r in S:
    mk=N(r['chip_number'] or r['part_number']); cur=r['is_chinese']; src=r['verification_source']
    issue=[]; prop=cur; info=None
    if r['category']=='OEM / LRU' or (r['category']=='Assembly / Module' and not r['chip_number']):
        o=OEM.get(N(r['manufacturer']))
        if o:
            maker,hq,chi,note,conf,override=o; info=(maker,hq,chi,note,conf)
            if override: prop=override; issue.append(note)
            elif not note.startswith('Correct'): issue.append(note)
        else: info=(r['manufacturer'].title(),r['country_of_origin'],'NO' if cur=='NO' else cur,'As in the unit sheet (company country). Not independently re-checked.','Sheet')
    else:
        m=maker_of(mk)
        o=OEM.get(N(r['manufacturer']))
        if m: info=m[1:]
        elif o: info=o[:5]
        else: info=(r['manufacturer'],'','?','Maker not identified from the marking.','Low')
        maker,hq,chi,note,conf=info
        if src=='COMMON CHINESE watchlist':
            issue.append('Import error (mine): the script labelled this "Various (China-assembled)", country China, 98% - the unit sheet only lists the number and where it is found. ')
        if chi=='NO' and cur=='YES':
            prop='COO-DEPENDENT'
            issue.append('Maker is not Chinese. "Chinese" is true only for the units your teardown found China-assembled; another unit of the same number may be assembled elsewhere. Check the country code on the package.')
        elif chi=='NO' and cur=='UNKNOWN' and r['verification_source'].startswith('Physical'):
            prop='NO (maker) - check COO code'
        elif chi in ('YES','YES?') and cur!='YES':
            prop='YES'; issue.append(f'Maker is Chinese ({maker}) but the record says {cur}.')
        elif chi=='?' and cur=='YES':
            prop='REVIEW'; issue.append('Maker not confirmed - Chinese only by watchlist.')
        for k,v in BAD.items():
            if mk==N(k): issue.append(v)
        if src=='COMMON CHINESE watchlist' and chi in ('YES','YES?') and prop==cur: prop='YES'
    if prop==cur and not issue: status='OK'
    elif prop==cur: status='OK - note'
    else: status='CHANGE PROPOSED'
    out.append([r['component_id'], r['chip_number'] or r['part_number'], r['component_name'], cur, src, r['supplier'], r['remarks'],
                r['manufacturer'], info[0], info[1], info[2], info[4], ' '.join(issue) or info[3], prop, status])
cols=['ID','Marking / part','Record name','Current verdict in app','Where the verdict came from (unit sheet)','Found in (product, from teardown)','Sheet remark',
      'Maker as recorded','Maker (checked)','Maker HQ country','Maker Chinese?','My confidence','Finding / reason','Proposed verdict','Status']
wb=Workbook(); H=Font(bold=True,color='FFFFFF'); HF=PatternFill('solid',fgColor='0B1A3A'); th=Side(style='thin',color='C9D2E3'); B=Border(top=th,bottom=th,left=th,right=th)
FILL={'CHANGE PROPOSED':'FDE2E1','OK - note':'FFF4DE','OK':'E6F4EA'}
def sheet(ws,rows,title):
    ws.title=title
    for c,h in enumerate(cols,1):
        x=ws.cell(row=1,column=c,value=h); x.font=H; x.fill=HF; x.border=B; x.alignment=Alignment(wrap_text=True,vertical='center')
    for r,row in enumerate(rows,2):
        for c,v in enumerate(row,1):
            x=ws.cell(row=r,column=c,value=v); x.border=B; x.alignment=Alignment(wrap_text=True,vertical='top')
            if c==15: x.fill=PatternFill('solid',fgColor=FILL[v])
    for i,w in enumerate([16,22,30,10,22,24,24,22,26,22,10,10,70,18,16],1): ws.column_dimensions[get_column_letter(i)].width=w
    ws.freeze_panes='C2'; ws.auto_filter.ref=f'A1:O{len(rows)+1}'
order={'CHANGE PROPOSED':0,'OK - note':1,'OK':2}
rows=sorted(out,key=lambda r:(order[r[14]], r[1]))
summ=wb.active
issues=[r for r in rows if r[14]!='OK']
sheet(wb.create_sheet(),issues,'Needs attention')
sheet(wb.create_sheet(),rows,'All 203 records')
summ.title='Summary'
c=collections.Counter(r[14] for r in out); cv=collections.Counter(r[3] for r in out)
lines=[('Catalogue audit - Trishakti Kavach (components_seed.json, 203 records)',True),
 ('Checked record by record against the makers\' known home countries (from knowledge; manufacturer websites could not be opened from here). Nothing in the app has been changed.',False),('',False),
 (f'Current verdicts: YES (Chinese) {cv["YES"]}, NO {cv["NO"]}, UNKNOWN {cv["UNKNOWN"]}',False),
 (f'Status: CHANGE PROPOSED {c["CHANGE PROPOSED"]}, OK with a note {c["OK - note"]}, OK {c["OK"]}',False),('',False),
 ('MAIN FINDING',True),
 ('STM32 chips are made by STMicroelectronics, a Swiss / French-Italian company - NOT a Chinese company. Your senior is right.',False),
 ('Why the app says Chinese: your unit\'s own Excel sheets. (1) The teardown sheet (KEY OBSNS) found specific STM32 chips marked "COO China" / "Made in China" in specific products, e.g. STM32F446RCT7 in MKS Servos (Taiwan). (2) The COMMON CHINESE sheet lists 24 chip numbers as a watchlist.',False),
 ('What went wrong: a chip\'s country of origin is decided per unit (where that chip was packaged), not by its part number. ST has a packaging plant in Shenzhen, China, and others in the Philippines, Malaysia and Morocco, so the same STM32 number can be China-assembled on one board and not on another. The app wrongly turned "found China-assembled in one product" into "this part number is Chinese".',False),
 ('My error: the import script I wrote filled the 24 watchlist rows with maker "Various (China-assembled)", country China and 98% confidence. Those words are not in your sheet. They made it look as if STM32 is made by a Chinese firm.',False),('',False),
 ('PROPOSED FIX (needs your approval)',True),
 ('1. Chips from non-Chinese makers that were China-assembled in your teardown (STM32, ADIN1300, SanDisk, MediaTek, Realtek): new verdict "COO-DEPENDENT" (amber): show the real maker and country, say the teardown found China-assembled units, and ask the inspector to read the country code on the package. If the code is CHN (or "Made in China"), the app turns RED automatically - it already cross-checks the "Other lines" field.',False),
 ('2. Chips whose MAKER is Chinese (ESP32, Allwinner H3, FORESEE, Motorcomm YT8531C, MacroSilicon MS1224, STCOMM ST3268A): stay RED.',False),
 ('3. Unconfirmed makers (AT7456, MT28-XS002, H4801G, Scorpion, Ascent Power): marked REVIEW until someone confirms.',False),
 ('4. Misread part numbers (STM32F26830, STM32F412Z6T6, STM32G4A1KCU6, RTL8119L, M2516KLE): re-read the chips and correct.',False),
 ('5. Company countries to correct: Sony = Japan (made in China), Tamron = Japan, u-blox = Switzerland, CubePilot = Australia (confirm factory), NXP = Netherlands.',False),('',False),
 ('POLICY QUESTION FOR YOUR SENIORS: does "Chinese origin NOT acceptable" mean the maker is Chinese, or also a non-Chinese chip packaged in China? The fix above shows both clearly; the senior decides which one rejects a part.',True),
 ('Sheets: "Needs attention" = only the rows with a finding; "All 203 records" = everything.',False)]
for i,(t,b) in enumerate(lines,1):
    x=summ.cell(row=i,column=1,value=t); x.font=Font(bold=b,size=13 if i==1 else 11); x.alignment=Alignment(wrap_text=True,vertical='top')
summ.column_dimensions['A'].width=150
p='/home/user/DCOV_DK/docs/data/Catalogue_Audit.xlsx'; wb.save(p)
print(p, c, cv)
for r in issues: print(r[14],'|',r[1],'|',r[3],'->',r[13],'|',r[8])
