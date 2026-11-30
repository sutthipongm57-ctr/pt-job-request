"""Build index.html from src/template.html + src/seed.json + src/orders.json
Usage: python tools/build.py"""
from pathlib import Path
R=Path(__file__).resolve().parent.parent
s=(R/'src/template.html').read_text(encoding='utf-8')
seed=(R/'src/seed.json').read_text(encoding='utf-8').replace('</','<\\/')
ordr=(R/'src/orders.json').read_text(encoding='utf-8').replace('</','<\\/')
assert 'const SEED=/*SEED*/[];' in s and 'const ORD_SEED=/*ORD*/[];' in s
s=s.replace('const SEED=/*SEED*/[];','const SEED='+seed+';',1).replace('const ORD_SEED=/*ORD*/[];','const ORD_SEED='+ordr+';',1)
(R/'index.html').write_text(s,encoding='utf-8');print('index.html built')
