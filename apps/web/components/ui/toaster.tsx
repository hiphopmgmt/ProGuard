"use client"

import { createContext, useCallback, useContext, useMemo, useRef, useState, type ReactNode } from "react"
import { Pin, Undo2, X } from "lucide-react"
import "./toaster.css"

type Tone = "info" | "success" | "error"
type Toast = { id: number; tone: Tone; message: string; pinned: boolean; leaving: boolean; onUndo?: () => void }
type Input = { message: string; tone?: Tone; onUndo?: () => void }

const ToastContext = createContext<{ push: (toast: Input) => void } | null>(null)
const sound = () => {
  if (typeof Audio === "undefined") return
  const audio = new Audio("/sounds/fears-to-fathom-notification.mp3")
  audio.volume = 0.45
  void audio.play().catch(() => undefined)
}

export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<Toast[]>([])
  const timers = useRef(new Map<number, number>())
  const dismiss = useCallback((id: number) => {
    window.clearTimeout(timers.current.get(id))
    timers.current.delete(id)
    setItems(current => current.map(item => item.id === id ? { ...item, leaving: true } : item))
    window.setTimeout(() => setItems(current => current.filter(item => item.id !== id)), 280)
  }, [])
  const arm = useCallback((id: number) => {
    window.clearTimeout(timers.current.get(id))
    timers.current.set(id, window.setTimeout(() => dismiss(id), 6000))
  }, [dismiss])
  const push = useCallback((toast: Input) => {
    const id = Date.now() + Math.floor(Math.random() * 1000)
    setItems(current => [...current, { id, tone: toast.tone || "info", message: toast.message, pinned: false, leaving: false, onUndo: toast.onUndo }])
    arm(id)
    sound()
  }, [arm])
  const api = useMemo(() => ({ push }), [push])
  return <ToastContext.Provider value={api}>
    {children}
    <div className="pg-toasts" aria-live="polite">
      {items.map(item => <article key={item.id} className={"pg-toast pg-toast-" + item.tone + (item.leaving ? " is-leaving" : "")} role={item.tone === "error" ? "alert" : "status"}>
        <p>{item.message}</p>
        <div>
          <button type="button" onClick={() => { item.onUndo?.(); dismiss(item.id) }}><Undo2 size={14} />Desfazer</button>
          <button type="button" aria-pressed={item.pinned} onClick={() => {
            const pinned = !item.pinned
            setItems(current => current.map(entry => entry.id === item.id ? { ...entry, pinned } : entry))
            if (pinned) window.clearTimeout(timers.current.get(item.id))
            else arm(item.id)
          }}><Pin size={14} />Pin</button>
          <button type="button" aria-label="Fechar aviso" onClick={() => dismiss(item.id)}><X size={14} /></button>
        </div>
      </article>)}
    </div>
  </ToastContext.Provider>
}

export function useToast() {
  const context = useContext(ToastContext)
  return useMemo(() => {
    const push = context?.push || (() => undefined)
    return {
      info: (message: string, onUndo?: () => void) => push({message, tone: "info", onUndo}),
      success: (message: string, onUndo?: () => void) => push({message, tone: "success", onUndo}),
      error: (message: string, onUndo?: () => void) => push({message, tone: "error", onUndo}),
    }
  }, [context])
}
