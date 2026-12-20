class MinuteClock {
  private listeners: Set<() => void> = new Set()
  private timer?: number
  private active: boolean = true

  subscribe(listener: () => void): void {
    this.listeners.add(listener)
    this.syncTimer()
  }

  unsubscribe(listener: () => void): void {
    this.listeners.delete(listener)
    this.syncTimer()
  }

  setActive(active: boolean): void {
    if (this.active == active) {
      return
    }
    this.active = active
    this.syncTimer()
    if (active) {
      this.tick()
    }
  }

  private tick(): void {
    this.listeners.forEach(listener => listener())
  }

  private syncTimer(): void {
    if (!this.active || this.listeners.size == 0) {
      clearInterval(this.timer)
      this.timer = undefined
    } else if (this.timer === undefined) {
      this.timer = setInterval((): void => this.tick(), 60000)
    }
  }
}

export const minuteClock = new MinuteClock()
