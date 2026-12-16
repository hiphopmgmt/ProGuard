"use client"

import { Fuel } from "lucide-react"
import { Gauge } from "./gauge-1"

export function FuelGauge({ value, size = 112 }: { value: number | null; size?: number }) {
  if (value == null || !Number.isFinite(value)) return <span className="fuel-gauge-empty">Nível não informado</span>
  const level = Math.max(0, Math.min(100, value))
  return <Gauge
    value={level}
    size={size}
    strokeWidth={8}
    showPercentage
    unit="%"
    icon={<Fuel size={Math.max(12, Math.round(size / 8))} aria-hidden />}
    aria-label={"Combustível " + level + "%"}
    transition={{ length: 700, delay: 0 }}
  />
}
