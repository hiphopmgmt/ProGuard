"use client"

import { useEffect, useRef } from "react"
import { useToast } from "./toaster"

export function FlashResult({status}: {status: {saved?: string; error?: string}}) {
  const toast = useToast()
  const seen = useRef("")
  useEffect(() => {
    const key = (status.saved || "") + "|" + (status.error || "")
    if (key === "|" || seen.current === key) return
    seen.current = key
    if (status.saved) toast.success("Alteração registrada.")
    if (status.error) toast.error("Não foi possível registrar a alteração. Verifique os dados, permissões e estado do registro.")
  }, [status.error, status.saved, toast])
  return null
}
