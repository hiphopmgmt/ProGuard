import {readFileSync,statSync} from 'node:fs';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {evaluateRelease} from './mary-release-gates.mjs';
// Offline, sanitized audit evaluator. No provider calls or credential reads.
export function releaseCheck(raw,now=new Date()){
 if(typeof raw!=='string'||Buffer.byteLength(raw)>65536)throw Error('Invalid audit file');
 const x=JSON.parse(raw);
 const evidence=Array.isArray(x)&&x.length===1?x[0]?.readiness_evidence:x?.readiness_evidence??x;
 const result=evaluateRelease(evidence,now);
 return {result,exitCode:result.status==='NO_GO'?2:0};
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 try{
  if(process.argv.length!==3)throw Error('Audit file required');
  const file=resolve(process.argv[2]);const info=statSync(file);if(!info.isFile()||info.size>65536)throw Error('Invalid audit file');
  const {result,exitCode}=releaseCheck(readFileSync(file,'utf8'));
  console.log(JSON.stringify(result,null,2));process.exitCode=exitCode;
 }catch{console.error('Invalid or missing sanitized audit evidence. No release authorization.');process.exitCode=1;}
}
