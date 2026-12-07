'use server';
import {redirect} from 'next/navigation';
import {configured,supabase} from '../../lib/supabase';
export async function login(form:FormData){if(!configured())redirect('/login');const email=String(form.get('email')||'').trim(),password=String(form.get('password')||'');if(!email||!password||email.length>254||password.length>1024)redirect('/login?error=1');const db=await supabase();const {error}=await db.auth.signInWithPassword({email,password});if(error)redirect('/login?error=1');redirect('/erp');}
export async function logout(){if(configured()){const db=await supabase();const {error}=await db.auth.signOut();if(error)redirect('/erp?logoutError=1');}redirect('/login');}
