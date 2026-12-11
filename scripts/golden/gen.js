const W=require('./web.js');const out={};
const nums=["1.234.567","1,234,567","1.234,56","1,234.56","1234,5","12,345","(1.000)","-2.5","abc","","1 000 000 đ","12.5","1.000.000,25","0,5","VNĐ 500.000","500.000 vnđ","1.2.3","12.34.567","1,2,3","1.23,5","-1.234","(1.234,5)","12345.678,9","1,234,567.89"];
out.parseNum=nums.map(x=>[x,W.parseNum(x)]);
out.norm=["Nguyễn Thị Chinh","AC1_SEGMT_DESC","TK KH có liên quan","Số tiền nguyên tệ","ĐÀO THỊ MINH"].map(x=>[x,W.norm(x)]);
out.fm=[1234567.891,-0.5,0,1e-9,-1e-9,-0.004,0.004,-1234.005,NaN].map(x=>[x,W.fm(x),W.fs(x),W.fp(x)]);
const hdrs=[["AC1_SEGMT","ac1_segmt_desc","CIF","Tên KH","TK KH có liên quan","GL","Loại tiền","Số tiền quy đổi","Số tiền nguyên tệ"],["Mã CB","Tên cán bộ","CIF","Tên KH","Số TK","Mã GL","CASA CK"]];
out.guessMap=hdrs.map(h=>[h,W.guessMap(h)]);
const aoa=[["BÁO CÁO"],hdrs[0],
 ["D19961009","NGUYEN THI CHINH","C1","KH 1","1000001",421100000,"VND",1,2.6e9],
 ["D01800420","Hàn Văn Vũ","C2","KH 2","1000002",421100000,"VND",1,9e8],
 ["D00000000","Ai đó","C3","KH 3","1000003","421100000","VND",1,4e8],
 ["","Đào Thị Minh","C4","KH 4","1000004","421100000","VND",1,"300.000.000"],
 ["D19961009","Nguyễn Thị Chinh","C1","KH 1","1000001",421100000,"VND",1,2.6e9],
 ["D19961009","Nguyễn Thị Chinh","C5","KH 5","1000005","421200000","VND",1,1e9],
 ["D02664463","Đào Thị Minh","C1","KH 1","1000009","421100000","VND",1,"abc"],
 ["D02664463","","","","","421100000","VND",1,5],
 ["","","","","","","","",""],
 ["D03837446","Lê Xuân Trường","C6","KH 6","1000006"," 4211 00000 ","VND",1,"(1.000)"],
 ["D03837446","Lê Xuân Trường","C2","KH 2","1000010","421100000","VND",1,"1.234,5"]];
out.findHeader=W.findHeader(aoa);
const map=W.guessMap(aoa[1]);const v=W.validate(aoa,1,map,W.EMP0);
out.validate={aoa,map,stats:v.stats,rows:v.rows,status:v.status.map(s=>({line:s.line,st:s.st,mis:s.mis,note:s.note}))};
const d=W.demoPeriods(W.EMP0);
out.demo=d.map(p=>({id:p.id,n:p.rows.length,first:p.rows[0],last:p.rows[p.rows.length-1],sumEnd:p.rows.reduce((a,r)=>a+r.end,0),sumAvg:p.rows.reduce((a,r)=>a+r.avg,0)}));
const c=W.compute(d[1],null,d[0]);
out.computeDemo={tot:c.tot,bl:c.bl,staff:c.staff.map(s=>({mis:s.mis,n:s.n,avg:s.avg,end:s.end,diff:s.diff,inc:s.inc,dec:s.dec})),top:W.topAbs(c.customers).map(x=>[x.cif,x.diff])};
// no-avg period chain
const p1={id:"2026-11",unit:"dong",hasAvg:false,rows:[{mis:"A",cif:"X",avg:null,end:2e9},{mis:"A",cif:"Y",avg:null,end:5e8},{mis:"B",cif:"Z",avg:null,end:9e8}]};
const p2={id:"2026-12",unit:"dong",hasAvg:false,rows:[{mis:"A",cif:"X",avg:null,end:2.6e9},{mis:"A",cif:"X",avg:null,end:1e8},{mis:"B",cif:"W",avg:null,end:4e8}]};
const c2=W.compute(p2,null,p1);out.computeNoAvg={tot:c2.tot,bl:c2.bl,bs:c2.bs,customers:c2.customers.map(x=>({mis:x.mis,cif:x.cif,avg:x.avg,end:x.end,diff:x.diff,lost:!!x.lost})),staff:c2.staff};
const c3=W.compute(p1,null,null);out.computeFirst={noBase:c3.noBase,tot:c3.tot};
const c4=W.compute(p2,"A",p1);out.computeScoped={tot:c4.tot};
out.prevOf=W.prevOf([{id:"2026-09"},{id:"2026-10"},{id:"2026-12"}],"2026-11").id;
// Bản số liệu theo ngày: báo cáo tháng dùng bản mới nhất, so với bản mới nhất của tháng trước
const snaps=[{id:"2026-10"},{id:"2026-11-28"},{id:"2026-11-05"},{id:"2026-12-02"},{id:"2026-12-11"},{id:"2026-12"}].sort((a,b)=>a.id.localeCompare(b.id));
out.snapshots={order:snaps.map(s=>s.id),months:W.months(snaps),
  latest:W.months(snaps).map(m=>[m,W.snapOf(snaps,m).id,(W.prevSnap(snaps,m)||{id:null}).id]),
  dlabel:["2026-12-02","2026-11"].map(x=>[x,W.dlabel(x)]),plabel:["2026-12-02","2026-11"].map(x=>[x,W.plabel(x)])};
// Ngày dữ liệu ở cột 5
const dcells=[46356,46356.75,20261210,"20261210","05/12/2026","5/12/2026","2026-12-05","2026-12-05T00:00:00","05-12-2026","05.12.2026","30/11/2026 00:00:00","46356","31/02/2026","13/13/2026","30-OCT-2026","30-Oct-2026","30-NOV-26","30NOV2026","30 NOV 2026","30/11/26","5.12.26","2026-11-30T08:00:00","2026-11-30 08:00:00.0","30-XYZ-2026","31-NOV-2026","OCT","abc","",null,421100000,1234.5,"Ngày dữ liệu"];
out.parseDateCell=dcells.map(v=>[v,W.parseDateCell(v)]);
out.findDataDate=[
 [["A","B","C","D","Ngày dữ liệu"],["x","x","x","x","10/12/2026"],["x","x","x","x","10/12/2026"],["x","x","x","x","09/12/2026"]],
 [["A","B","C","D","E"],["x","x","x","x",46356],["x","x","x","x","30/11/2026"]],
 [["Báo cáo ngày","","","","05/12/2026"],["A","B","C","D","E"],["x","x","x","x",""]],
 [["A","B","C","D","E"],["x","x","x","x","T1"]],
 [["A","B","C"],["x","y"]],
].map(a=>[a,W.findDataDate(a)]);
// Ngày báo cáo: câu "Đến ngày …" ở bất kỳ ô nào của mọi trang tính
const rs=(...sh)=>sh.map((aoa,i)=>({name:i?"Trang"+(i+1):"CASA",aoa}));
out.findReportDate=[
 rs([["BÁO CÁO SỐ DƯ CASA"],["","","","","Đến ngày 30/11/2026"],["A","B"]]),
 rs([["ĐẾN NGÀY: 30-NOV-26."]]),
 rs([["Từ ngày 01/11/2026 đến ngày 30/11/2026"]]),
 rs([["Đến ngày:","",46356]]),
 rs([["Đến ngày","30/11/2026"]]),
 rs([["Đến ngày","Báo cáo","30/11/2026"]]),
 rs([["Số liệu đến ngày 30 tháng 11 năm 2026"]]),
 rs([["Đến ngày 5 tháng 12 2026"]]),
 rs([["Đến ngày","Ngày 30 tháng 11 năm 2026"]]),
 rs([["den ngay 05/12/2026"]]),
 rs([["Đến ngày 30/11/2026"],["Đến ngày 29/11/2026"],["x","Đến ngày 30/11/2026"]]),
 rs([["Đến ngày hôm nay"]]),
 rs([["Đến ngày 31/02/2026"]]),
 rs([["Báo cáo"],["x"]]),
 rs([["A"]],[["Đến ngày 10/12/2026"]]),
 rs([[46356,"đến ngày 2026-12-01T00:00:00"]]),
 rs([["Đến ngày"],["30/11/2026"]]),
 rs([["Đến ngày",""],["","30/11/2026"]]),
].map(a=>[a,-1,W.findReportDate(a)]);
// Câu "đến ngày" trong dòng dữ liệu (dưới tiêu đề, headerRow=2) chỉ dùng khi không có câu nào khác
out.date1904=[[44891,false],[44891,true],["46356",true]].map(([v,f])=>[v,f,W.parseDateCell(v,f)]);
out.findReportDate.push(...[
 [rs([["BÁO CÁO"],["Đến ngày 30/11/2026"],["CIF","Ghi chú"],["C1","Thu phí đến ngày 01/01/2025"]]),2],
 [rs([["BÁO CÁO"],["x"],["CIF","Ghi chú"],["C1","Thu phí đến ngày 01/01/2025"]]),2],
 [rs([["CIF","Ghi chú"],["C1","đến ngày 01/01/2025"]],[["Đến ngày 10/12/2026"]]),0],
].map(([a,h])=>[a,h,W.findReportDate(a,h)]));
require('fs').writeFileSync('golden.json',JSON.stringify(out,(k,v)=>typeof v==="number"&&!Number.isFinite(v)?"NaN":v,1));
console.log(JSON.stringify(out.validate.stats),out.demo.map(x=>x.n),out.computeDemo.tot,out.computeNoAvg.tot);
