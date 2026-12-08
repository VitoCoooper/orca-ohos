import { containPanZoomView, getFittedPanZoomView, getPanZoomFitScale, getPanZoomViewOffset,
  PanZoomPoint, PanZoomSize, PanZoomView, panView, zoomViewAt } from '../orca/mobile'

@Component
export struct OrcaImagePreview {
  @Prop @Watch('sourceChanged') source: string = ''
  @Prop label: string = ''
  @Prop upscale: boolean = false
  @Prop @Watch('reset') resetRequest: number = 0
  onFailure: () => void = () => {}
  onZoom: (zoomed: boolean) => void = () => {}
  @State private content: PanZoomSize = { width: 0, height: 0 }
  @State private viewport: PanZoomSize = { width: 0, height: 0 }
  @State private view: PanZoomView = { zoom: 1, center: { x: 0, y: 0 } }
  private panStart?: PanZoomView
  private pinchStart?: PanZoomView
  private pinchAnchor: PanZoomPoint = { x: 0, y: 0 }

  aboutToDisappear(): void { this.onZoom(false) }

  private sourceChanged(): void {
    this.content = { width: 0, height: 0 }
    this.reset()
  }

  private fit(): number { return getPanZoomFitScale(this.content, this.viewport, 16, this.upscale) }

  private reset(): void {
    this.panStart = undefined
    this.pinchStart = undefined
    this.view = getFittedPanZoomView(this.content)
    this.onZoom(false)
  }

  private resize(area: Area): void {
    this.viewport = { width: Number(area.width), height: Number(area.height) }
    this.panStart = undefined
    this.pinchStart = undefined
    this.view = containPanZoomView(this.view, { content: this.content, viewport: this.viewport, fitScale: this.fit() })
  }

  private imageReady(width: number, height: number): void {
    if (width <= 0 || height <= 0 || (width === this.content.width && height === this.content.height)) return
    this.content = { width, height }
    this.reset()
  }

  private point(event: GestureEvent): PanZoomPoint {
    return { x: event.pinchCenterX, y: event.pinchCenterY }
  }

  private zoom(start: PanZoomView, next: number, anchor: PanZoomPoint, target: PanZoomPoint): void {
    if (this.content.width <= 0 || !Number.isFinite(next) || next <= 0) return
    this.view = zoomViewAt({ view: start, nextZoom: next, anchor, target, viewport: this.viewport,
      fitScale: this.fit(), content: this.content, contain: true })
    this.onZoom(this.view.zoom !== 1)
  }

  private doubleTap(event: GestureEvent): void {
    if (this.view.zoom !== 1) { this.reset(); return }
    const finger = event.fingerList[0]
    const point: PanZoomPoint = finger ? { x: finger.localX, y: finger.localY } :
      { x: this.viewport.width / 2, y: this.viewport.height / 2 }
    const actual = 1 / this.fit()
    this.zoom(this.view, actual > 1.5 ? actual : 2.5, point, point)
  }

  private imagePosition(): PanZoomPoint {
    return getPanZoomViewOffset(this.view, this.viewport, this.fit() * this.view.zoom)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Image(this.source)
        .width(this.content.width > 0 ? this.content.width * this.fit() : '100%')
        .height(this.content.height > 0 ? this.content.height * this.fit() : '100%')
        .autoResize(false).objectFit(ImageFit.Contain)
        .scale({ x: this.view.zoom, y: this.view.zoom, centerX: 0, centerY: 0 })
        .position(this.content.width > 0 ? this.imagePosition() : { x: 0, y: 0 })
        .accessibilityText(this.label)
        .onComplete((event) => { if (event) this.imageReady(event.width, event.height) })
        .onError(() => this.onFailure())
    }.width('100%').layoutWeight(1).clip(true)
      .onAreaChange((_before: Area, after: Area) => this.resize(after))
      .gesture(GestureGroup(GestureMode.Exclusive,
        PinchGesture({ fingers: 2 })
          .onActionStart((event: GestureEvent) => { this.pinchStart = this.view; this.pinchAnchor = this.point(event) })
          .onActionUpdate((event: GestureEvent) => {
            if (this.pinchStart) this.zoom(this.pinchStart, this.pinchStart.zoom * event.scale, this.pinchAnchor, this.point(event))
          }),
        PanGesture().onActionStart(() => { this.panStart = this.view })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.panStart || this.content.width <= 0) return
            this.view = panView(this.panStart, { x: event.offsetX, y: event.offsetY },
              this.fit() * this.panStart.zoom, this.content, this.viewport)
          }),
        TapGesture({ count: 2 }).onAction((event: GestureEvent) => this.doubleTap(event))))
  }
}
