declare module '*/wails/runtime.js' {
  export const Call: { ByName(name: string, ...args: unknown[]): Promise<unknown> }
}
