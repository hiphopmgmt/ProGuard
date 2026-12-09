'use client';
import {useFormStatus} from 'react-dom';import {LoaderCircle} from 'lucide-react';import type {ComponentProps} from 'react';
export function PendingSubmit({children,pendingLabel='Salvando...',disabled,...props}:ComponentProps<'button'>&{pendingLabel?:string}){const {pending}=useFormStatus();return <button {...props} type="submit" disabled={pending||disabled} aria-busy={pending}>{pending?<><LoaderCircle size={16} className="erp-action-spinner" aria-hidden="true"/><span role="status">{pendingLabel}</span></>:children}</button>}
