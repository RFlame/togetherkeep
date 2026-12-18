from pathlib import Path
f=Path('report.html')
s=f.read_text('utf8')
s=s.replace('<h2>安装记录与验收说明</h2>','<h2>安装记录与验收说明</h2><p><a href="README.md">查看安装记录与验收说明</a></p>')
f.write_text(s,'utf8')

