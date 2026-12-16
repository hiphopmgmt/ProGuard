"use client"

import { Fuel } from "lucide-react"
import { Gauge } from "./gauge-1"

export function FuelGauge({ value, size = 112 }: { value: number | null; size?: number }) {
  const known = value != null && Number.isFinite(value)
  const level = known ? Math.max(0, Math.min(100, value)) : 0
  return <Gauge
    value={level}
    size={size}
    strokeWidth={10}
    gapPercent={0}
    showPercentage
    readout={known ? undefined : "—"}
    secondary="#d5deea"
    unit="%"
    icon={<Fuel size={Math.max(14, Math.round(size / 6))} aria-hidden />}
    aria-label={known ? "Combustível " + level + "%" : "Nível de combustível não informado"}
    transition={{ length: 700, delay: 0 }}
  />
}
