export interface PairingOffer {
  endpoint: string
  deviceToken: string
  publicKeyB64: string
}
export function parsePairing(input: string): PairingOffer
export class WireSession {
  constructor(offer: PairingOffer, random: (length: number) => Uint8Array)
  hello(): string
  auth(ready: string): string
  confirm(frame: string): void
  open(frame: string): string
  seal(text: string): string
}
