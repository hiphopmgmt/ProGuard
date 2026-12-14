// Every decoder receives bytes on stdin, never an uploaded path or URL.
// Executables and models are provisioned by the host. No on-demand downloads.
import {execFile} from "node:child_process";
import {accessSync, constants, statSync} from "node:fs";
import {isAbsolute} from "node:path";

export function hostFile(path, executable = true) {
  try {
    if (!path || !isAbsolute(path) || !statSync(path).isFile()) return false;
    accessSync(path, executable ? constants.X_OK : constants.R_OK);
    return true;
  } catch { return false; }
}

export function mediaError(code) {
  return Object.assign(new Error("Media review unavailable"), {code});
}

export function pipe(binary, args, input, timeout, maxBuffer) {
  if(!hostFile(binary) || timeout <= 0) throw mediaError("config");
  return new Promise((resolve,reject)=>{
    const limiter = process.platform==="linux" && hostFile("/usr/bin/prlimit");
    const command = limiter ? "/usr/bin/prlimit" : binary;
    const options = limiter ? ["--as=1610612736","--nofile=64","--cpu=60","--",binary,...args] : args;
    const child = execFile(command, options, {
      timeout, maxBuffer, encoding:"buffer", killSignal:"SIGKILL",
      env:{LANG:"C", OMP_THREAD_LIMIT:"1", OMP_NUM_THREADS:"2", OPENBLAS_NUM_THREADS:"1"},
    }, (error,out)=> {
      if(error) reject(mediaError(error.killed ? "timeout":"decode"));
      else resolve(out);
    });
    // A bounded decoder can close stdin once a first page or frame is ready.
    child.stdin.on("error", (e)=>{if(e.code!=="EPIPE")child.kill("SIGKILL");});
    child.stdin.end(input);
  });
}
