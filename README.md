# Pro. Technology Dept. Job Request

เว็บลงทะเบียนและติดตามงานของแผนก Production Technology (Orbray Thailand) – ต้นแบบแบบ HTML ไฟล์เดียว

> ⚠️ Repo นี้เป็น **Private** เพราะ `index.html` มีข้อมูลงานจริง ยอดสั่งซื้อ และรายชื่อพนักงานฝังอยู่ อย่าเปลี่ยนเป็น Public หรือเปิด GitHub Pages จนกว่าจะแยกข้อมูลออกจากโค้ด

## ใช้งาน
ดาวน์โหลด `index.html` แล้วเปิดด้วย Chrome / Edge ได้เลย (ข้อมูลที่แก้ไขเก็บในเบราว์เซอร์ของเครื่องนั้น – สำรองเป็น .json ได้ในหน้า นำเข้า / นำออก)

## โครงสร้าง
| ไฟล์ | |
|---|---|
| `index.html` | เว็บที่ใช้งาน (สร้างจากไฟล์ใน `src/`) |
| `src/template.html` | โค้ดหน้าเว็บ (HTML/CSS/JS) |
| `src/seed.json` | ข้อมูลงานจาก WORK_FOLLOW_UP_LIST (ชีต Raw data) |
| `src/orders.json` | ข้อมูลสั่งซื้อจาก List_Order_Supply_For_Technology |
| `tools/mkseed.py` | แปลง Work Follow Up List → `src/seed.json` |
| `tools/build.py` | รวมไฟล์ใน `src/` → `index.html` |

## อัปเดตข้อมูลงานจาก Excel
```
pip install openpyxl
python tools/mkseed.py WORK_FOLLOW_UP_LIST_2026E.xlsx
python tools/build.py
```
ไฟล์ List Order Supply นำเข้าได้จากหน้าเว็บ (นำเข้า / นำออก) โดยไม่ต้อง build ใหม่
