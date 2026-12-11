#!/usr/bin/env python3
"""Trích các hàm nghiệp vụ JavaScript từ bản web (claude-artifact/index.html) thành web.js
để sinh số liệu chuẩn (golden.json) cho unit test của CasaCore (iOS)."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
s = (ROOT / "claude-artifact" / "index.html").read_text(encoding="utf-8")
def grab(start, end):
    i = s.index(start); j = s.index(end, i); return s[i:j]
code = (grab('const EMP0=', 'const VIEWS=') + grab('const norm=', 'let BL=') + grab('const prevOf=', 'const nowStr=')
        + "const nowStr=()=>'x';\n" + grab('const glNorm=', '/* Lưu trữ') + grab('const FIELDS=', 'async function readWorkbook')
        + grab('function validate(', '/* ============ THÀNH PHẦN'))
out = Path(__file__).with_name("web.js")
out.write_text(code + "\nmodule.exports={EMP0,norm,fm,fs,fp,plabel,short,prevOf,mkey,months,snapOf,prevSnap,dlabel,parseDateCell,findDataDate,findReportDate,dateInText,foldVi,colName,glNorm,FIELDS,guessMap,findHeader,parseNum,validate,compute,topAbs,rng,demoPeriods};\n", encoding="utf-8")
print("Đã tạo", out)
