export class LaunchIntents {
  private pending: string = ''
  private listener?: (uri: string) => void

  submit(uri: string): void {
    if (this.listener) this.listener(uri)
    else this.pending = uri
  }

  listen(listener: (uri: string) => void): () => void {
    this.listener = listener
    if (this.pending) {
      const uri = this.pending
      this.pending = ''
      listener(uri)
    }
    return () => {
      if (this.listener === listener) this.listener = undefined
    }
  }
}

export const launchIntents = new LaunchIntents()
