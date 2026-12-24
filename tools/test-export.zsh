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
let output=try PortableExport.data(venues:[conf],journals:[journal],trackers:[])
try output.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
SWIFT
xcrun swiftc -module-cache-path "$stage/modules" "$stage/main.swift" source/[A-Z]*.swift -o "$stage/test"
"$stage/test" "$stage/example.json"
node - "$stage/example.json" <<'NODE'
const d=require('./clients/shared/model.js'),assert=require('assert/strict');
const backup=require(process.argv[2]);
assert.equal(backup.version,1);
assert.doesNotMatch(JSON.stringify(backup),/PRIVATE|https:|password|cookie|token/i);
const saved=d.merge([],backup.papers);
assert.equal(saved.length,2);
assert.equal(saved[0].assessment,'4');
assert.equal(saved[0].rating,'3.50');
assert.equal(saved[1].status,'pending');
assert.deepEqual(d.describe(saved,'Test User')[0].authorRoles,['第二作者','通讯作者','尾作者']);
console.log('PASS Mac → portable JSON, authors, scores and sensitive link exclusion')
NODE
