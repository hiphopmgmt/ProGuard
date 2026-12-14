import {centerAction} from './actions';
import {MaryInbox} from './mary-inbox';
import {validCenterRequest} from '../../../lib/mary-center';

export default async function MaryPage({searchParams}:{
  searchParams:Promise<{thread?:string;page?:string}>;
}) {
  const params=await searchParams;
  const selection={thread:params.thread??null,page:Number(params.page??0)};
  const result=await centerAction(validCenterRequest(selection)?selection:{thread:null,page:0});
  return <MaryInbox key={selection.thread ?? selection.page} initial={result}/>;
}
