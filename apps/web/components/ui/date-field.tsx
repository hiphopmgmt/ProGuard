"use client"

import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react"
import { createPortal } from "react-dom"
import { alignFixed } from "./pop-place"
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
function displayOf(value: string, mode: "date" | "datetime") {
  const day = value.slice(0, 10)
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) return ""
  const shown = day.slice(8, 10) + "/" + day.slice(5, 7) + "/" + day.slice(0, 4)
  return mode === "datetime" && value.length >= 16 ? shown + " " + value.slice(11, 16) : shown
}
function realDay(year: number, month: number, date: number) {
  const next = new Date(Date.UTC(year, month - 1, date))
  return next.getUTCFullYear() === year && next.getUTCMonth() === month - 1 && next.getUTCDate() === date
}
function parseTyped(raw: string, mode: "date" | "datetime") {
  const text = raw.trim()
  if (!text) return ""
  const match = text.match(/^(\d{1,2})[\/.-](\d{1,2})[\/.-](\d{4})(?:\s+(\d{1,2}):(\d{2}))?$/) || text.match(/^(\d{4})-(\d{2})-(\d{2})(?:[T\s](\d{1,2}):(\d{2}))?$/)
  if (!match) return null
  const iso = match[0].includes("-") && match[1].length === 4
  const year = Number(iso ? match[1] : match[3])
  const month = Number(iso ? match[2] : match[2])
  const date = Number(iso ? match[3] : match[1])
  if (!realDay(year, month, date)) return null
  const day = String(year).padStart(4, "0") + "-" + String(month).padStart(2, "0") + "-" + String(date).padStart(2, "0")
  if (mode === "date" || match[4] == null) return day
  const hour = String(Number(match[4])).padStart(2, "0")
  const minute = match[5] == null ? "00" : match[5]
  if (Number(hour) > 23 || Number(minute) > 59) return null
  return day + "T" + hour + ":" + minute
}

type Props = {
  name?: string
  mode?: "date" | "datetime"
  value?: string
  defaultValue?: string
  onChange?: (value: string) => void
  required?: boolean
  disabled?: boolean
  allowEmpty?: boolean
  min?: string
  max?: string
  "aria-label"?: string
}

function allowed(day: string, min?: string, max?: string) {
  if (min && day < min.slice(0, 10)) return false
  if (max && day > max.slice(0, 10)) return false
  return true
}

export function DateField({ name, allowEmpty, mode = "datetime", value, defaultValue, onChange, required, disabled, min, max, ...props }: Props) {
  const today = fortalezaDay()
  const initial = (value || defaultValue || "").trim()
  const [day, setDay] = useState(initial.slice(0, 10) || today)
  const [time, setTime] = useState(initial.slice(11, 16) || fortalezaTime())
  const [open, setOpen] = useState(false)
  const [cursor, setCursor] = useState(day.slice(0, 7))
  const [host, setHost] = useState<HTMLElement | null>(null)
  const [typed, setTyped] = useState("")
  const typing = useRef(false)
  const root = useRef<HTMLDivElement>(null)
  const pop = useRef<HTMLDivElement>(null)
  const submitted = allowEmpty && value != null ? value : mode === "date" ? day : day + "T" + time
  useEffect(() => {
    if (value == null) return
    const next = value.trim()
    if (!next) return
    if (allowEmpty) setCursor(next.slice(0, 7))
    setDay(next.slice(0, 10))
    if (mode === "datetime" && next.length >= 16) setTime(next.slice(11, 16))
  }, [value, mode, allowEmpty])
  useEffect(() => {
    if (typing.current) return
    setTyped(displayOf(submitted, mode))
  }, [submitted, mode])
  useEffect(() => {
    if (!open) return
    function close(event: MouseEvent) {
      const target = event.target
      if (target instanceof Node && (root.current?.contains(target) || pop.current?.contains(target))) return
      setOpen(false)
    }
    document.addEventListener("mousedown", close)
    return () => document.removeEventListener("mousedown", close)
  }, [open])
  useLayoutEffect(() => {
    if (!open) return
    const button = root.current?.querySelector(".pg-date-open")
    const panel = pop.current
    if (!(button instanceof HTMLElement) || !panel) return
    const place = () => alignFixed(button, panel, 280)
    place()
    window.addEventListener("resize", place)
    window.addEventListener("scroll", place, true)
    return () => {
      window.removeEventListener("resize", place)
      window.removeEventListener("scroll", place, true)
    }
  }, [open, cursor, mode])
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
    const committed = mode === "date" ? next : next + "T" + time
    setTyped(displayOf(committed, mode))
    onChange?.(committed)
  }
  function reveal() {
    const button = root.current?.querySelector(".pg-date-open")
    setHost(button?.closest("dialog") ?? document.body)
    setOpen(current => !current)
  }
  function commitTyped(raw: string) {
    const parsed = parseTyped(raw, mode)
    if (parsed == null) {
      setTyped(displayOf(submitted, mode))
      return
    }
    if (!parsed) {
      if (!allowEmpty) {
        setTyped(displayOf(submitted, mode))
        return
      }
      setTyped("")
      onChange?.("")
      return
    }
    if (!allowed(parsed.slice(0, 10), min, max)) {
      setTyped(displayOf(submitted, mode))
      return
    }
    const committed = mode === "datetime" && parsed.length < 16 ? parsed + "T" + time : parsed
    setDay(committed.slice(0, 10))
    setCursor(committed.slice(0, 7))
    if (mode === "datetime") setTime(committed.slice(11, 16))
    setTyped(displayOf(committed, mode))
    onChange?.(committed)
  }
  function chooseTime(next: string) {
    setTime(next)
    const committed = day + "T" + next
    setTyped(displayOf(committed, mode))
    onChange?.(committed)
  }
  const cells = Array.from({ length: month.start + month.days }, (_, index) => {
    if (index < month.start) return null
    const date = index - month.start + 1
    return month.year + "-" + String(month.monthNumber).padStart(2, "0") + "-" + String(date).padStart(2, "0")
  })
  return <div className="pg-date" ref={root}>
    <div className="pg-date-entry">
      <input className="pg-date-typed" inputMode="numeric" autoComplete="off" placeholder={mode === "datetime" ? "DD/MM/AAAA HH:MM" : "DD/MM/AAAA"} aria-label={props["aria-label"]} value={typed} disabled={disabled} required={required} onFocus={() => { typing.current = true }} onChange={event => {
        const next = event.target.value
        setTyped(next)
        const parsed = parseTyped(next, mode)
        if (parsed && allowed(parsed.slice(0, 10), min, max)) {
          const committed = mode === "datetime" && parsed.length < 16 ? parsed + "T" + time : parsed
          setDay(committed.slice(0, 10))
          setCursor(committed.slice(0, 7))
          if (mode === "datetime") setTime(committed.slice(11, 16))
          onChange?.(committed)
        } else if (!next.trim() && allowEmpty) onChange?.("")
      }} onBlur={event => { typing.current = false; commitTyped(event.target.value) }} />
      <button type="button" className="pg-date-open" aria-label="Abrir calendário" aria-expanded={open} disabled={disabled} onClick={reveal}>▾</button>
    </div>
    {open && host && createPortal(<div ref={pop} className="pg-date-pop" role="dialog" aria-label="Calendário">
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
    </div>, host)}
    <input type="hidden" name={name} value={submitted} required={required} />
  </div>
}
