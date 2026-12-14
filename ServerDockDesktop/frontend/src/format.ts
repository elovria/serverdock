import type { Entry, Metrics, Point } from './api.ts'

export const supported = ['AWS Lightsail', 'Vultr', 'Hetzner Cloud', 'BandwagonHost']
export const periods = [1, 6, 24, 168, 720] as const
export type Period = (typeof periods)[number]
export type ChartMode = 'resources' | 'network'
export const ratio = (used: number, total: number) => (total > 0 ? used / total : 0)
export const clamp = (value: number, min = 0, max = 1) => Math.max(min, Math.min(max, value))
export const percent = (fraction: number) => Math.round(fraction * 100) + '%'
export function bytes(value?: number, binary = false, digits = 2): string {
  if (value === undefined || !Number.isFinite(value) || value < 0) return '—'
  const base = binary ? 1024 : 1000
  const units = binary ? ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB'] : ['B', 'KB', 'MB', 'GB', 'TB', 'PB']
  const scale = clamp(Math.floor(Math.log(Math.max(1, value)) / Math.log(base) + 1e-10), 0, units.length - 1)
  const size = value / base ** scale
  return Number(size.toFixed(scale === 0 ? 0 : digits)) + ' ' + units[scale]
}
export function uptime(seconds: number, zh: boolean) {
  const days = Math.floor(seconds / 86400),
    hours = Math.floor(seconds / 3600) % 24,
    mins = Math.floor(seconds / 60) % 60
  if (days) return zh ? `${days} 天 ${hours} 小时` : `${days}d ${hours}h`
  if (hours) return zh ? `${hours} 小时 ${mins} 分` : `${hours}h ${mins}m`
  return zh ? `${mins} 分钟` : `${mins}m`
}
export const clock = (date: string | number, short = false) =>
  new Date(date).toTimeString().slice(0, short ? 5 : 8)
export const day = (date: string | number, zh: boolean) =>
  new Date(date).toLocaleDateString(zh ? 'zh-CN' : 'en-US', { month: 'short', day: 'numeric' })
export const parentPath = (path: string) => path.replace(/\/+$/, '').split('/').slice(0, -1).join('/') || '/'
export const match = (name: string, query: string) =>
  name.toLocaleLowerCase().includes(query.trim().toLocaleLowerCase())
export function filtered(entries: Entry[], query: string, hidden: boolean) {
  return entries.filter((x) => (hidden || !x.name.startsWith('.')) && match(x.name, query))
}
export function point(m: Metrics): Point {
  return {
    at: Date.parse(m.timestamp),
    cpu: m.cpuUsage,
    memory: ratio(m.memoryUsed, m.memoryTotal),
    down: m.networkDownloadRate,
    up: m.networkUploadRate,
  }
}

// Compact long ranges by pixel bucket and preserve the first, last and both
// series' extrema. Hover always reads from the original samples.
export function reducePoints(data: Point[], width: number, mode: ChartMode): Point[] {
  const buckets = Math.max(1, Math.floor(width / 4))
  if (data.length <= buckets * 4) return data
  const fields = mode === 'network' ? (['up', 'down'] as const) : (['cpu', 'memory'] as const)
  const output: Point[] = []
  for (let start = 0, i = 0; i < buckets; i++) {
    const end = Math.floor(((i + 1) * data.length) / buckets)
    const keep = new Set([start, end - 1])
    for (const field of fields) {
      let low = start,
        high = start
      for (let n = start + 1; n < end; n++) {
        if (data[n][field] < data[low][field]) low = n
        if (data[n][field] > data[high][field]) high = n
      }
      keep.add(low)
      keep.add(high)
    }
    for (const n of [...keep].sort((x, y) => x - y)) output.push(data[n])
    start = end
  }
  return output
}
export function nearest(data: Point[], at: number): Point | undefined {
  let lo = 0,
    hi = data.length
  while (lo < hi) {
    const mid = Math.floor((lo + hi) / 2)
    if (data[mid].at < at) lo = mid + 1
    else hi = mid
  }
  return lo && (!data[lo] || at - data[lo - 1].at <= data[lo].at - at) ? data[lo - 1] : data[lo]
}
export function segments(data: Point[], maxGap: number) {
  const out: Point[][] = []
  for (let i = 0; i < data.length; i++) {
    if (i === 0 || data[i].at - data[i - 1].at > maxGap) out.push([])
    out[out.length - 1].push(data[i])
  }
  return out
}
