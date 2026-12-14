import { useEffect, useMemo, useRef, useState } from 'react'
import { call, errorText } from './api'
import type { Point } from './api'
import { bytes, clamp, clock, day, nearest, percent, periods, reducePoints, segments } from './format'
import type { ChartMode, Period } from './format'
import { Notice, useLanguage, Wait } from './ui'

type Props = { session: string; live: Point[]; demo: boolean; mode: ChartMode }
export function Trend({ session, live, demo, mode }: Props) {
  const { zh, t } = useLanguage()
  const [hours, setHours] = useState<Period>(6)
  const [history, setHistory] = useState<Point[]>([])
  const [pending, setPending] = useState(true)
  const [issue, setIssue] = useState('')
  const [cursor, setCursor] = useState<number>()
  const box = useRef<HTMLDivElement>(null)
  const [width, setWidth] = useState(580)
  const network = mode === 'network'
  useEffect(() => {
    const observer = new ResizeObserver((entries) =>
      setWidth(Math.max(150, Math.floor(entries[0].contentRect.width))),
    )
    observer.observe(box.current!)
    return () => observer.disconnect()
  }, [])
  useEffect(() => {
    let current = true
    setCursor(undefined)
    setPending(true)
    setIssue('')
    setHistory([])
    call('History', session, hours)
      .then((points) => {
        if (current) setHistory(points)
      })
      .catch((e) => {
        if (current) setIssue(errorText(e))
      })
      .finally(() => {
        if (current) setPending(false)
      })
    return () => {
      current = false
    }
  }, [session, hours])
  const end = Math.max(history.at(-1)?.at || 0, live.at(-1)?.at || 0) || Date.now()
  const first = Math.min(history[0]?.at || end, live[0]?.at || end)
  const span = Math.min(hours * 3600_000, Math.max(60_000, end - first))
  const begin = end - span
  const data = useMemo(() => {
    const from = live[0]?.at ?? Infinity
    return history.filter((p) => p.at >= begin && p.at < from).concat(live.filter((p) => p.at >= begin))
  }, [history, live, begin])
  const height = 155,
    right = width - (network ? 84 : 46),
    left = 5,
    size = right - left,
    bottom = height - 6
  const maxGap = demo ? Math.max(180000, span / 160) : 180000
  const lines = useMemo(
    () =>
      segments(data, maxGap).map((group) =>
        reducePoints(group, Math.max(15, (size * group.length) / data.length), mode),
      ),
    [data, maxGap, size, mode],
  )
  const peak = data.reduce((m, p) => Math.max(m, ...(network ? [p.down, p.up] : [p.cpu, p.memory])), 0)
  const top = network
    ? Math.max(
        1,
        Math.ceil(peak / 10 ** Math.floor(Math.log10(peak || 1))) * 10 ** Math.floor(Math.log10(peak || 1)),
      )
    : clamp(Math.ceil((peak + 0.04) * 5) / 5, 0.4, 1)
  const x = (at: number) => left + clamp((at - begin) / span) * size
  const y = (v: number) => bottom - (bottom - 6) * clamp(v / top)
  const fields = network ? (['down', 'up'] as const) : (['cpu', 'memory'] as const)
  const colors = network ? ['var(--blue)', 'var(--teal)'] : ['var(--blue)', 'var(--purple)']
  const labels = network ? [t('Download', '下载'), t('Upload', '上传')] : ['CPU', t('Memory', '内存')]
  const fmt = (v: number) => (network ? bytes(v, false, 1) + '/s' : percent(v))
  const active = cursor !== undefined ? nearest(data, cursor) : data.at(-1)
  const title = network ? t('Network activity', '网络趋势') : t('Resource usage', '资源趋势')
  const marker = active ? x(active.at) : 0
  return (
    <section className="panel trend">
      <div className="barline">
        <h2>{title}</h2>
        <div className="segmented" aria-label={t('Time range', '时间范围')} role="group">
          {periods.map((h) => (
            <button key={h} aria-pressed={hours === h} onClick={() => setHours(h)}>
              {h <= 24 ? h + 'H' : h / 24 + 'D'}
            </button>
          ))}
        </div>
      </div>
      <div className="legend">
        {fields.map((field, i) => (
          <span key={field}>
            <i style={{ background: colors[i] }} />
            {labels[i]} <b>{active ? fmt(active[field]) : '—'}</b>
          </span>
        ))}
        <time>{active && day(active.at, zh) + ' ' + clock(active.at, span >= 300000)}</time>
      </div>
      <div ref={box} className="plot">
        {pending ? (
          <Wait />
        ) : issue ? (
          <Notice text={issue} />
        ) : data.length < 2 ? (
          <div className="wait">
            {t('The trend appears after two readings.', '取得两次采样后会显示趋势。')}
          </div>
        ) : (
          <svg
            width={width}
            height={height + 23}
            role="img"
            aria-label={title}
            tabIndex={0}
            onPointerMove={(e) =>
              setCursor(
                begin +
                  span * clamp((e.clientX - e.currentTarget.getBoundingClientRect().left - left) / size),
              )
            }
            onPointerLeave={() => setCursor(undefined)}
            onBlur={() => setCursor(undefined)}
            onKeyDown={(e) => {
              if (e.key === 'Escape') {
                setCursor(undefined)
                return
              }
              if (!active || !['ArrowLeft', 'ArrowRight'].includes(e.key)) return
              e.preventDefault()
              const index = clamp(data.indexOf(active) + (e.key === 'ArrowLeft' ? -1 : 1), 0, data.length - 1)
              setCursor(data[index].at)
            }}
          >
            <defs>
              <linearGradient id="series-fill" x2="0%" y2="100%">
                <stop stopColor={colors[0]} stopOpacity=".14" />
                <stop offset="1" stopColor={colors[0]} stopOpacity=".01" />
              </linearGradient>
            </defs>
            {[0, 1, 2, 3, 4].map((i) => {
              const v = (i * top) / 4
              const tick = begin + (span * i) / 4
              return (
                <g key={i}>
                  <path className="grid" d={`M${left} ${y(v)}H${right}`} />
                  <text x={width - 1} y={y(v) + 4} textAnchor="end">
                    {fmt(v)}
                  </text>
                  <text
                    x={x(tick)}
                    y={height + 16}
                    textAnchor={i === 0 ? 'start' : i === 4 ? 'end' : 'middle'}
                  >
                    {span > 86400000 ? day(tick, zh) : clock(tick, span >= 300000)}
                  </text>
                </g>
              )
            })}
            {fields.map((field, i) =>
              lines.map((group, j) => {
                const start = group[0],
                  last = group.at(-1)!
                if (group.length === 1)
                  return (
                    <circle key={field + j} cx={x(start.at)} cy={y(start[field])} r="2.5" fill={colors[i]} />
                  )
                const d = group
                  .map((p, k) => `${k ? 'L' : 'M'}${x(p.at).toFixed(1)},${y(p[field]).toFixed(1)}`)
                  .join('')
                return (
                  <g key={field + j}>
                    {i === 0 && <path d={d + `V${bottom}H${x(start.at)}Z`} fill="url(#series-fill)" />}
                    <path
                      d={d}
                      stroke={colors[i]}
                      fill="none"
                      strokeWidth="2.1"
                      strokeLinejoin="round"
                      strokeLinecap="round"
                    />
                    {j === lines.length - 1 && (
                      <circle cx={x(last.at)} cy={y(last[field])} r={3} fill={colors[i]} />
                    )}
                  </g>
                )
              }),
            )}
            {cursor !== undefined && active && (
              <g>
                <path stroke="var(--muted)" strokeDasharray="3 3" d={`M${marker} 5V${bottom}`} />
                {fields.map((field, i) => (
                  <circle
                    key={field}
                    cx={marker}
                    cy={y(active[field])}
                    r="4"
                    stroke="var(--panel)"
                    strokeWidth="1.6"
                    fill={colors[i]}
                  />
                ))}
              </g>
            )}
          </svg>
        )}
      </div>
    </section>
  )
}
