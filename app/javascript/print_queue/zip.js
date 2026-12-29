const END = 0x06054b50
const END_BYTES = 22
const LONGEST_COMMENT = 0xffff
const LARGE_LOCATOR = 0x07064b50
const LARGE_END = 0x06064b50
const FILE = 0x04034b50
const LISTED = 0x02014b50
const LARGE_FIELD = 1
// In place of a number that's in the file's large (zip64) form.
const ELSEWHERE = 0xffffffff
const STORED = 0
const DEFLATED = 8
// What's unpacked at once. The browser does all of one piece before anything
// can stop it, and a byte can become a thousand, so this is at most 16 MB.
const PIECE = 16 * 1024

// Reads a zip that may be hostile. The browser unpacks, but doesn't read the
// listing; libraries that do believe the sizes in it.
//
//   const zip = new Zip(buffer)
//   for (const entry of zip.entries()) entry.name
//   await zip.unpack(entry, (count) => { ... })   // => its bytes
//
// unpack's second argument is told of bytes as they're used, whatever size
// the zip claims, and throws to stop. Anything wrong with the zip throws too.
export class Zip {
  constructor(buffer) {
    this.bytes = new Uint8Array(buffer)
    this.view = new DataView(buffer)
  }

  * entries() {
    let { at, count } = this.listing()
    for (; count > 0; count--) {
      this.expect(LISTED, at)
      const nameEnd = at + 46 + this.view.getUint16(at + 28, true)
      const fieldsEnd = nameEnd + this.view.getUint16(at + 30, true)
      yield {
        name: new TextDecoder().decode(this.bytes.subarray(at + 46, nameEnd)),
        compression: this.view.getUint16(at + 10, true),
        ...this.place(at, nameEnd, fieldsEnd)
      }
      at = fieldsEnd + this.view.getUint16(at + 32, true)
    }
  }

  async unpack({ compression, size, at }, spend) {
    this.expect(FILE, at)
    const start = at + 30 + this.view.getUint16(at + 26, true) + this.view.getUint16(at + 28, true)
    const packed = this.bytes.subarray(start, start + size)
    if (packed.length !== size) throw new Error("Cut off")

    // Reading it is work too, even when nothing comes out.
    spend(size)
    if (compression === STORED) return packed
    if (compression !== DEFLATED) throw new Error("Packed some other way")

    return this.inflate(packed, spend)
  }

  async inflate(packed, spend) {
    let at = 0
    const source = new ReadableStream({
      pull(controller) {
        if (at < packed.length) controller.enqueue(packed.slice(at, at += PIECE))
        else controller.close()
      }
    }, { highWaterMark: 0 })
    const reader = source.pipeThrough(new DecompressionStream("deflate-raw")).getReader()
    const pieces = []
    let length = 0
    try {
      for (let next = await reader.read(); !next.done; next = await reader.read()) {
        // The packed size is spent already.
        spend(Math.max(length + next.value.length - packed.length, 0) - Math.max(length - packed.length, 0))
        length += next.value.length
        pieces.push(next.value)
      }
    } catch (error) {
      reader.cancel().catch(() => {})
      throw error
    }

    const bytes = new Uint8Array(length)
    let filled = 0
    for (const piece of pieces) {
      bytes.set(piece, filled)
      filled += piece.length
    }
    return bytes
  }

  // Where the listing starts, and how many files are in it.
  listing() {
    let end = this.bytes.length - END_BYTES
    const last = Math.max(end - LONGEST_COMMENT, 0)
    while (end >= last && this.view.getUint32(end, true) !== END) end--
    if (end < last) throw new Error("Not a zip")

    if (end >= 20 && this.view.getUint32(end - 20, true) === LARGE_LOCATOR) {
      const large = this.large(end - 12)
      this.expect(LARGE_END, large)
      return { count: this.large(large + 32), at: this.large(large + 48) }
    }
    return { count: this.view.getUint16(end + 10, true), at: this.view.getUint32(end + 16, true) }
  }

  // A file's packed size, and where it is. Some programs write the large form
  // for small files too.
  place(listed, fields, fieldsEnd) {
    let size = this.view.getUint32(listed + 20, true)
    let at = this.view.getUint32(listed + 42, true)
    while (fields + 4 <= fieldsEnd && this.view.getUint16(fields, true) !== LARGE_FIELD) fields += 4 + this.view.getUint16(fields + 2, true)
    if (fields + 4 <= fieldsEnd) {
      // Only the numbers that are elsewhere, in this order.
      let next = fields + 4
      if (this.view.getUint32(listed + 24, true) === ELSEWHERE) next += 8
      if (size === ELSEWHERE) {
        size = this.large(next)
        next += 8
      }
      if (at === ELSEWHERE) at = this.large(next)
    }
    return { size, at }
  }

  large(at) {
    return Number(this.view.getBigUint64(at, true))
  }

  expect(signature, at) {
    if (this.view.getUint32(at, true) !== signature) throw new Error("Not a zip")
  }
}
