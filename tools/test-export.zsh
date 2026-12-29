#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
stage=$(mktemp -d "${TMPDIR:-/tmp}/pd-export.XXXXXX")
trap 'rm -rf "$stage"' EXIT
sed '/^let app = NSApplication.shared/,$d' source/main.swift > "$stage/main.swift"
cat >> "$stage/main.swift" <<'SWIFT'
let example = Paper(byline:AuthorByline(names:["Example Author","Test User"],corresponding:["Test User"],complete:true),number:"42",title:"Example",status:.pending,reviews:3,averageRating:"3.50",overallAssessments:["4"])
let conf = Venue(name:"ACL ARR 2026", detail:"", console:"aclweb.org/ACL/ARR/2026/October/Authors", pending:1,withdrawn:0,rejected:0,papers:[example])
let journal = IEEEManuscript(number:"T-15",title:"Example Journal",status:"Under Review",publication:"Journal",overview:URL(string:"https://ieee.submission.researchexchange.com/submission/submissionBoard/PRIVATE/"))
let springer=IEEEManuscript(number:"T-15",title:"Springer example",status:"Accepted",publication:"Test journal",overview:nil,springer:true)
let taylor=IEEEManuscript(number:"T-15",title:"Taylor sample",status:"With Editor",publication:"Test journal",overview:nil,publisher:"Taylor & Francis")
let wiley=IEEEManuscript(number:"T-15",title:"Wiley sample",status:"Article Accepted",publication:"Test journal",overview:nil,publisher:"Wiley")
let tracker=ElsevierPaper(title:"Example tracking",status:"Under Review",number:"DEMO-D-26-00123",publication:"Measurement",firstAuthor:nil,correspondingAuthor:nil,submittedOn:"2026-09-16",reviewsCompleted:"0",reviewsAccepted:"1",reviewsInvited:"2+",lastReviewActivity:nil,statusUpdatedOn:"2026-12-29")
let output=try PortableExport.data(venues:[conf],journals:[journal,springer,taylor,wiley],trackers:[tracker])
try output.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
func attempt(_ id:String,_ title:String,_ status:PaperStatus,_ day:Double?=nil)->Paper {
    Paper(number:id,title:title,status:status,reviews:nil,averageRating:nil,submittedAt:day.map{$0*86400})
}
let rows = [
    attempt("a","Study: A",.accepted), attempt("b","Study A",.pending,2),
    attempt("c","Untitled",.pending),attempt("d","Untitled",.pending),
    attempt("e","Round",.accepted,1),attempt("f","Round",.pending,2),
    attempt("g","Tie",.accepted,2),attempt("h","Tie",.pending,2),
    attempt("i","Score +",.pending),attempt("j","Score",.pending),
    attempt("k","Closed",.withdrawn),attempt("l","Closed",.rejected),
    attempt("m","Repeat",.pending),attempt("n","Repeat",.pending)
]
let sample = Venue(name:"Example",detail:"",console:"Example/Authors",pending:0,withdrawn:0,rejected:0,papers:rows)
let initial = SubmissionIndex(venues:[sample],ieee:[],elsevier:[])
let first = sample.attemptID(rows[0]), second = sample.attemptID(rows[1])
let group = initial.decisions[first]!.group
let defaults=UserDefaults.standard
var results=[[String:Any]]()
for mode in ["auto",SubmissionIndex.separate,second] {
    let choices=mode=="auto" ? [String:String]() : [group:mode]
    defaults.removeVolatileDomain(forName:UserDefaults.argumentDomain)
    defaults.setVolatileDomain([SubmissionIndex.choiceKey:choices],forName:UserDefaults.argumentDomain)
    let index=SubmissionIndex(venues:[sample],ieee:[],elsevier:[],choices:choices)
    let active=rows.filter{!index.excluded(sample.attemptID($0))}.map(\.number)
    let data=try PortableExport.data(venues:[sample],journals:[],trackers:[])
    results.append(["active":active,"backup":try JSONSerialization.jsonObject(with:data)])
}
defaults.removeVolatileDomain(forName:UserDefaults.argumentDomain)
try JSONSerialization.data(withJSONObject:results).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
SWIFT
xcrun swiftc -module-cache-path "$stage/modules" "$stage/main.swift" source/[A-Z]*.swift -o "$stage/test"
"$stage/test" "$stage/example.json" "$stage/cases.json"
for target in windows android ios; do
    python3 -B clients/tools/prepare.py "$target" "$stage/$target"
done
node - "$stage/example.json" "$stage" <<'NODE'
const d=require('./clients/shared/model.js'),assert=require('assert/strict');
const backup=require(process.argv[2]);
assert.equal(backup.version,1);
assert.doesNotMatch(JSON.stringify(backup),/PRIVATE|https:|password|cookie|token/i);
const saved=d.merge([],backup.papers);
assert.equal(saved.length,6);
const tracked=saved[5];
assert.deepEqual([tracked.source,tracked.date,tracked.statusUpdatedOn,tracked.reviewsCompleted,
  tracked.reviewsAccepted,tracked.reviewsInvited],['Elsevier','2026-09-16','2026-12-29','0','1','2+']);
assert.equal(saved[3].source,'Taylor & Francis');
assert.equal(saved[4].source,'Wiley');
assert.equal(saved[4].status,'accepted');
assert.equal(new Set(saved.map(row=>row.id)).size,6);
assert.equal(saved[2].source,'Springer Nature');
assert.equal(saved[2].status,'accepted');
assert.equal(saved[0].assessment,'4');
assert.equal(saved[0].rating,'3.50');
assert.equal(saved[1].status,'pending');
assert.deepEqual(d.describe(saved,'Test User')[0].authorRoles,['第二作者','通讯作者','尾作者']);
console.log('PASS Mac → portable JSON, authors, scores and sensitive link exclusion')
const dir=process.argv[3],cases=require(dir+'/cases.json');
assert.deepEqual(cases[0].active,['a','c','d','f','g','i','j','m']);
for(const [name,model] of [['windows',require(dir+'/windows/ui/model.js')],['android',require(dir+'/android/ui/model.js')],['ios',require(dir+'/ios/ui/model.js')],['wechat',require('./clients/wechat/mini/model.js')]]){
  for(const {active,backup} of cases){
    const rows=model.merge([],backup.papers);
    const ids=ps=>model.describe(ps,'').filter(p=>p.active).map(p=>p.number);
    assert.deepEqual(ids(rows),active);
    assert.deepEqual(ids(rows.map(({transferMode,transferIDs,superseded,...p})=>p)),cases[0].active);
    assert.deepEqual(ids(model.merge([],JSON.parse(JSON.stringify(rows)))),active);
  }
  console.log('PASS macOS and '+name+' same-title automatic, separate and manual selections');
}
NODE
