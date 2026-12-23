import {spawnSync} from 'node:child_process';
import {isAbsolute} from 'node:path';

// These fixtures create temporary databases and install legacy functions.
// Use a dedicated local cluster. Never inherit a remote database URL.
export function psql(database,args){
 const socket=process.env.MARY_DISPOSABLE_PG_SOCKET;
 const flags=['-X','-d',database,'-v','ON_ERROR_STOP=1',...args];
 if(!socket)return spawnSync('sudo',['-u','postgres','psql',...flags],{encoding:'utf8'});
 if(!isAbsolute(socket)||socket.includes(','))throw Error('Expected a local PostgreSQL socket directory');
 const result=spawnSync('psql',['-h',socket,...flags],{encoding:'utf8',env:{PATH:process.env.PATH,LC_ALL:'C.UTF-8'}});
 if(result.error)throw result.error;
 if(args.at(-1)==='select 1'&&result.status!==0)throw Error('Disposable PostgreSQL unavailable');
 return result;
}
