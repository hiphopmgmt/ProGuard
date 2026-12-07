'use client';
import dynamic from 'next/dynamic';
import {PageSkeleton} from '../components/ui-states';
const Workspace=dynamic(()=>import('./workspace'),{ssr:false,loading:()=> <PageSkeleton/>});
export default function ClientPreview(){return <Workspace/>;}
