"use client"

import { useEffect, useMemo, useRef, useState } from "react"
import "./date-field.css"

function fortalezaDay(date = new Date()) {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "America/Fortaleza", year: "numeric", month: "2-digit", day: "2-digit" }).format(date)
}
function fortalezaTime(date = new Date()) {
  return new Intl.DateTimeFormat("en-GB", { timeZone: "America/Fortaleza", hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).format(date)
}
function shiftDay(day: string, amount: number) {
  const [year, month, date] = day.split("-").map(Number)
  const next = new Date(Date.UTC(year, month - 1, date + amount))
  return next.toISOString().slice(0, 10)
}
function nextSaturday(day: string) {
  const [year, month, date] = day.split("-").map(Number)
  const current = new Date(Date.UTC(year, month - 1, date))
  const weekday = current.getUTCDay()
  return shiftDay(day, weekday === 6 ? 0 : 6 - weekday)
}
function labelOf(day: string) {
  const [year, month, date] = day.split("-").map(Number)
  return new Date(Date.UTC(year, month - 1, date)).toLocaleDateString("pt-BR", { day: "2-digit", month: "short", year: "numeric", timeZone: "UTC" })
}

type Props = {
  name?: string
  mode?: "date" | "datetime"
  value?: string
  defaultValue?: string
  onChange?: (value: string) => void
  required?: boolean
  disabled?: boolean
  min?: string
  max?: string
  "aria-label"?: string
}

function allowed(day: string, min?: string, max?: string) {
  if (min && day < min.slice(0, 10)) return false
  if (max && day > max.slice(0, 10)) return false
  return true
}

export function DateField({ name, mode = "datetime", value, defaultValue, onChange, required, disabled, min, max, ...props }: Props) {
  const today = fortalezaDay()
  const initial = (value || defaultValue || "").trim()
  const [day, setDay] = useState(initial.slice(0, 10) || today)
  const [time, setTime] = useState(initial.slice(11, 16) || fortalezaTime())
  const [open, setOpen] = useState(false)
  const [cursor, setCursor] = useState(day.slice(0, 7))
  const [place, setPlace] = useState<{top: number; left: number; width: number} | null>(null)
  const root = useRef<HTMLDivElement>(null)
  const submitted = mode === "date" ? day : day + "T" + time
  useEffect(() => {
    if (value == null) return
    const next = value.trim()
    if (!next) return
    setDay(next.slice(0, 10))
    if (mode === "datetime" && next.length >= 16) setTime(next.slice(11, 16))
  }, [value, mode])
  useEffect(() => {
    if (!open) return
    function close(event: MouseEvent) {
      if (event.target instanceof Node && root.current?.contains(event.target)) return
      setOpen(false)
    }
    document.addEventListener("mousedown", close)
    return () => document.removeEventListener("mousedown", close)
  }, [open])
  const month = useMemo(() => {
    const [year, monthNumber] = cursor.split("-").map(Number)
    const first = new Date(Date.UTC(year, monthNumber - 1, 1))
    const start = first.getUTCDay()
    const days = new Date(Date.UTC(year, monthNumber, 0)).getUTCDate()
    return { year, monthNumber, start, days, title: first.toLocaleDateString("pt-BR", { month: "long", year: "numeric", timeZone: "UTC" }) }
  }, [cursor])
  function choose(next: string) {
    if (!allowed(next, min, max)) return
    setDay(next)
    setCursor(next.slice(0, 7))
    onChange?.(mode === "date" ? next : next + "T" + time)
  }
  function reveal() {
    const button = root.current?.querySelector("button")
    const rect = button?.getBoundingClientRect()
    const host = button?.closest("dialog")?.getBoundingClientRect()
    if (!rect) return
    const width = Math.min(280, window.innerWidth - 16)
    const originTop = host?.top ?? 0
    const originLeft = host?.left ?? 0
    let left = rect.left - originLeft
    if (rect.left + width > window.innerWidth - 8) left = Math.max(8, window.innerWidth - 8 - width) - originLeft
    let top = rect.bottom - originTop + 6
    if (rect.bottom + 340 > window.innerHeight) top = Math.max(8, rect.top - originTop - 340)
    setPlace({top, left, width})
    setOpen(current => !current)
  }
  function chooseTime(next: string) {
    setTime(next)
    onChange?.(day + "T" + next)
  }
  const cells = Array.from({ length: month.start + month.days }, (_, index) => {
    if (index < month.start) return null
    const date = index - month.start + 1
    return month.year + "-" + String(month.monthNumber).padStart(2, "0") + "-" + String(date).padStart(2, "0")
  })
  return <div className="pg-date" ref={root}>
    <button type="button" className="pg-date-button" aria-label={props["aria-label"]} aria-expanded={open} disabled={disabled} onClick={reveal}>
      <strong>{labelOf(day)}</strong>
      {mode === "datetime" && <small>{time}</small>}
    </button>
    {open && <div className="pg-date-pop" role="dialog" aria-label="Calendário" style={place ? {position: "fixed", top: place.top, left: place.left, width: place.width} : undefined}>
      <div className="pg-date-shortcuts">
        <button type="button" onClick={() => choose(today)}>Hoje</button>
        <button type="button" onClick={() => choose(shiftDay(today, 1))}>Amanhã</button>
        <button type="button" onClick={() => choose(nextSaturday(today))}>Fim de Semana</button>
      </div>
      <div className="pg-date-nav">
        <button type="button" aria-label="Mês anterior" onClick={() => setCursor(shiftDay(cursor + "-01", -1).slice(0, 7))}>‹</button>
        <strong>{month.title}</strong>
        <button type="button" aria-label="Próximo mês" onClick={() => setCursor(shiftDay(cursor + "-01", 32).slice(0, 7))}>›</button>
      </div>
      <div className="pg-date-grid" aria-label={month.title}>
        {["D", "S", "T", "Q", "Q", "S", "S"].map((item, index) => <span key={item + index}>{item}</span>)}
        {cells.map((item, index) => item
          ? <button type="button" key={item} aria-pressed={item === day} disabled={!allowed(item, min, max)} onClick={() => choose(item)}>{Number(item.slice(8))}</button>
          : <i key={"empty" + index} />)}
      </div>
      {mode === "datetime" && <label>Hora<input type="time" value={time} onChange={event => chooseTime(event.target.value)} /></label>}
    </div>}
    <input type="hidden" name={name} value={submitted} required={required} />
  </div>
}
