import { Call } from '/wails/runtime.js'

export interface Server {
  id: string
  revision: string
  name: string
  host: string
  port: number
  username: string
  authentication: 'key' | 'password'
  keyFile?: string
  fingerprint: string
  provider: string
  instance?: string
  region?: string
  quotaGB?: number
  sessionOnly?: boolean
  hasLoginSecret: boolean
  hasCloudSecret: boolean
}
export type Identity = { algorithm: string; fingerprint: string }
export type Secrets = { password?: string; token?: string; accessID?: string; sessionToken?: string }
export type Draft = { server: Server; secrets: Secrets; clearLogin: boolean; clearCloud: boolean }
export type Overview = {
  version: string
  platform: string
  architecture: string
  demo: boolean
  isolated: boolean
  servers: Server[]
}
export type Metrics = {
  timestamp: string
  cpuUsage: number
  cpuCores: number
  cpuUser: number
  cpuSystem: number
  cpuIOWait: number
  memoryTotal: number
  memoryUsed: number
  memoryAvailable: number
  swapTotal: number
  swapUsed: number
  diskTotal: number
  diskUsed: number
  networkDownloadRate: number
  networkUploadRate: number
  networkReceivedTotal: number
  networkSentTotal: number
  networkInterface: string
  uptime: number
  load1: number
  load5: number
  load15: number
  operatingSystem: string
}
export type Point = { at: number; cpu: number; memory: number; up: number; down: number }
export type Traffic = {
  used: number
  limit?: number
  remaining?: number
  usagePercentage?: number
  inbound?: number
  outbound?: number
  nextReset: string
  lastUpdated: string
  quotaSource: string
}
export type Entry = {
  name: string
  path: string
  kind: 'directory' | 'file' | 'symbolicLink' | 'other'
  size: number
  modifiedAt: string
}
export type Listing = { path: string; entries: Entry[] }
export type Inventory = {
  processes: { pid: number; name: string; user: string; cpu: number; memory: number }[]
  services: { unit: string; active: string; state: string; description: string }[]
  limited: boolean
}
type Bindings = {
  Overview: () => Overview
  SetDemo: (enable: boolean) => void
  Select: (id: string, revision: string) => string
  Disconnect: (key: string) => void
  ChooseKey: () => string
  Copy: (text: string) => void
  Probe: (host: string, port: number) => Identity
  Save: (draft: Draft, confirmed: boolean) => { server: Server; warning: string }
  Remove: (id: string, revision: string) => void
  Status: (key: string) => { metrics: Metrics; warning: string }
  History: (key: string, hours: number) => Point[]
  Traffic: (key: string) => Traffic
  Files: (key: string, path: string) => Listing
  Transfer: (key: string, direction: 'upload' | 'download', remote: string) => string
  CancelTransfer: (key: string) => void
  Inventory: (key: string, kind: 'processes' | 'services') => Inventory
  OpenShell: (key: string, cols: number, rows: number) => string
  ReadShell: (key: string, id: string) => { closed: boolean; data: string }
  WriteShell: (key: string, id: string, input: string) => void
  ResizeShell: (key: string, id: string, cols: number, rows: number) => void
  CloseShell: (key: string, id: string) => void
}

export function call<K extends keyof Bindings>(
  method: K,
  ...args: Parameters<Bindings[K]>
): Promise<ReturnType<Bindings[K]>> {
  return Call.ByName('main.Desktop.' + method, ...args) as Promise<ReturnType<Bindings[K]>>
}
export const errorText = (error: unknown) => (error instanceof Error ? error.message : String(error))
