import type {Metadata} from 'next';
import Demo from './demo';
import './demo.css';
export const metadata:Metadata={title:'ProGuard | Demonstração funcional',robots:{index:false,follow:false}};
export default function DemoPage(){return <Demo/>;}
