"""Convert WORK_FOLLOW_UP_LIST (sheet 'Raw data', table from row 24) to src/seed.json
Usage: python tools/mkseed.py WORK_FOLLOW_UP_LIST_2026x.xlsx"""
import openpyxl,json,sys,datetime,warnings
from pathlib import Path
warnings.filterwarnings('ignore')
R=Path(__file__).resolve().parent.parent
wb=openpyxl.load_workbook(sys.argv[1],data_only=True);ws=wb['Raw data']
keys=['reg','section','dept','cat','no','detail','jobType','subJob','lv','design','tooling','support','status','subStatus','ach','actionDate','planDate','finMonth']
out=[]
for r in ws.iter_rows(min_row=24,min_col=2,max_col=19,values_only=True):
    if all(v in (None,'') for v in r): continue
    d={}
    for k,v in zip(keys,r):
        if isinstance(v,datetime.datetime): v=v.strftime('%Y-%m-%d')
        elif v is None: v=''
        elif k=='ach': v=round(float(v),4) if v!='' else 0
        elif isinstance(v,float) and v.is_integer(): v=str(int(v))
        elif not isinstance(v,str): v=str(v)
        else: v=v.strip()
        d[k]=v
    if d['no'] or d['detail']: out.append(d)
(R/'src/seed.json').write_text(json.dumps(out,ensure_ascii=False),encoding='utf-8');print(len(out),'jobs')
