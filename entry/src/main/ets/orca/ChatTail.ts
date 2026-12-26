// 对齐移动端 onEndDistance。只有读者主动滚动才能改变跟随状态，布局变化只更新按钮。
export class ChatTail {
  following: boolean = true
  showLatest: boolean = false

  measure(distance: number, byReader: boolean): void {
    if (byReader) this.following = distance <= 1
    this.showLatest = !this.following && distance > 80
  }

  jump(): void {
    this.following = true
    this.showLatest = false
  }
}
