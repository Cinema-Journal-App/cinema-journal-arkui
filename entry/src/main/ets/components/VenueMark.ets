import { logos } from '../model/Logos'
import { Venue } from '../model/Venues'
import { muted } from './Design'

@ComponentV2
export struct VenueMark {
  @Require @Param venue: Venue
  @Param side: number = 42

  build() {
    if (this.venue.logo && logos.has(this.venue.logo)) {
      Image(logos.get(this.venue.logo)!.source).width(this.side).height(this.side)
        .objectFit(ImageFit.Contain).borderRadius(this.side / 4).clip(true)
    } else {
      Text(this.venue.unknown ? '?' : (this.venue.chain || this.venue.name).slice(0, 2))
        .fontSize(this.side * .33).maxLines(1).fontWeight(FontWeight.Bold).fontColor(Color.White)
        .backgroundColor(this.venue.unknown ? muted : '#827E4A').textAlign(TextAlign.Center)
        .width(this.side).height(this.side).borderRadius(this.side / 4)
    }
  }
}
