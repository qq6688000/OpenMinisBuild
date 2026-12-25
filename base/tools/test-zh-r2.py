from pathlib import Path
import re
r=Path(__file__).resolve().parent.parent
zh=dict(x.split('\t',1) for x in (r/'common/zh-Hans.tsv').read_text().splitlines() if x)
w=(r/'statusbar/MSBDWindowChrome.x').read_text()
opts=w.split('NSArray *sections = @[',1)[1].split('NSMutableArray *items',1)[0]
ids=re.findall(r'@\[@"([^"]+)", @"([^"]+)"\]',opts)
assert len(ids)==12 and all(a in zh and a!=zh[a] for a,_ in ids)
assert 'initWithTitle:MSBDZH(entry[0])' in w and 'NSString *layout = entry[1]' in w
f=(r/'statusbar/macstatusbarprefs/MSBRootListController.m').read_text()
texts=re.findall(r'@"[A-Za-z]+": @"([^"]+)"',f.split('static NSString *MSBGroupedRowSentence',1)[1].split('}; });',1)[0])
assert len(texts)==16 and all(a in zh for a in texts)
assert 'MSBDZH(words[rowKey])' in f
s=(r/'statusbar/MSBDSystemMenus.m').read_text()
assert all(f'MSBDZH(@"{a}")' in s for a in ('Overview','Displays','Storage','Memory','Support','%@ (%d-core CPU)','%lu installed'))
assert 'DMAboutLabelAt(MSBDZH(pair[0])' in s
assert '[pair[0] isEqualToString:@"Serial number"] ? @"(hidden in log)"' in s
format_tokens=re.compile(r'%(?:\d+\$)?[-+#0 .\d*]*(?:hh|ll|h|l|z|t|j)?(?:[@aAdieEfFgGousxXcCp%])')
# The battery labels also include #%-style placeholders and literal numeric percentages, not printf formats.
def tokens(s):
    s=re.sub(r'(?<=[#0-9])%(?!%)','',s)
    return format_tokens.findall(s)
assert all(tokens(a)==tokens(b) and a.count('#%')==b.count('#%') for a,b in zh.items())
print('12 layout options, 16 settings paragraphs, 5 About tabs; formatting and raw IDs preserved.')
