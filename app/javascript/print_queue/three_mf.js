import { BufferAttribute, BufferGeometry, Color, Group, Matrix4, Mesh, MeshStandardMaterial, unzipSync } from "three"

// Builds what a 3MF puts on the plate. three.js has a loader of its own, but
// it looks objects up by id alone, and ids are only unique within one of the
// file's models: with two models using the same id it draws the wrong part.
//
//   parse3mf(buffer, "#5b9bd5")   // => a Group; throws when it can't be shown
//
// Parts show in their own colors, or the one given. Pictures wrapped around a
// part aren't shown, and a file with a lattice, which this doesn't draw, is
// refused rather than shown without it.
//
// The file is treated as hostile: one that unpacks too large, lists too much
// or repeats its objects too often is refused before it can hang the page.
// The first four are for all of the file's models together.
const MAX_UNPACKED = 100 * 1024 * 1024
const MAX_MODELS = 500
// Tags, opening and closing, and what's written in them. Reading them can't
// be stopped once it starts, so they're counted first. A file this full
// (330,000 corners and 660,000 triangles) takes a few seconds to open.
const MAX_TAGS = 1_000_000
const MAX_ATTRIBUTES = 5_000_000
// Namespaces declared times tags. The browser looks a prefix up among all of
// them, so a small file with many of both would take minutes to read.
const MAX_LOOKUPS = 20_000_000
// Longer than any twelve numbers.
const MAX_TRANSFORM = 1000
// Drawn each time the part turns.
const MAX_TRIANGLES = 20_000_000
const MAX_PLACED = 20_000
const MAX_DEPTH = 16
const START = "_rels/.rels"
const MODEL_RELATIONSHIP = "http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"
const USUAL_MODEL = "3D/3dmodel.model"
// A triangle's attributes: its corners, and a color for each.
const CORNERS = [ "v1", "v2", "v3" ]
const COLORS = [ "p1", "p2", "p3" ]

export function parse3mf(buffer, color) {
  return new ThreeMf(buffer, color).build()
}

class ThreeMf {
  constructor(buffer, color) {
    this.archive = new Archive(buffer)
    this.color = color
    this.models = new Map()
    this.placed = 0
    this.triangles = 0
  }

  build() {
    const group = new Group()
    const root = this.rootPath()
    for (const item of this.model(root).items) this.place(item, new Matrix4(), 1, group)
    return group
  }

  rootPath() {
    const start = this.archive.has(START) ? this.archive.xml(START) : null
    const relationship = children(start, "Relationship").find((element) => element.getAttribute("Type") === MODEL_RELATIONSHIP)
    return entryKey(relationship?.getAttribute("Target") || USUAL_MODEL)
  }

  // One of the file's models: what its build places, and its own objects and
  // colors by id.
  model(path) {
    if (!this.models.has(path)) this.models.set(path, this.readModel(path))
    return this.models.get(path)
  }

  readModel(path) {
    if (this.models.size >= MAX_MODELS) throw new Error("Too many models")

    const element = this.archive.xml(path)
    if (element.localName !== "model") throw new Error("Not a model")
    if (element.getElementsByTagNameNS("*", "beamlattice").length > 0) throw new Error("A lattice isn't drawn")

    const model = { items: children(child(element, "build"), "item").map((item) => readPlacement(item, path)), objects: new Map(), colors: new Map() }
    for (const resource of child(element, "resources")?.children || []) {
      const id = resource.getAttribute("id")
      if (resource.localName === "object") {
        if (model.objects.has(id)) throw new Error("Two objects with one id")

        model.objects.set(id, { element: resource })
      } else if (resource.localName === "basematerials") {
        model.colors.set(id, children(resource, "base").map((base) => readColor(base.getAttribute("displaycolor"))))
      } else if (resource.localName === "colorgroup") {
        model.colors.set(id, children(resource, "color").map((one) => readColor(one.getAttribute("color"))))
      }
    }
    return model
  }

  // An object as it's placed: { components } or { geometry, material,
  // triangles }. Read the first time it's used, and only then, as it can be
  // placed thousands of times. One this can't draw is refused, not left out.
  object({ path, id }) {
    const model = this.model(path)
    const object = model.objects.get(id)
    if (!object) throw new Error("No such object")

    if (object.element) {
      const { element } = object
      delete object.element
      const components = children(child(element, "components"), "component")
      const mesh = child(element, "mesh")
      if (components.length > 0 === Boolean(mesh)) throw new Error("Not an object this can draw")

      if (mesh) {
        Object.assign(object, this.shape(element, mesh, model.colors))
      } else {
        object.components = components.map((component) => readPlacement(component, path))
      }
    }
    return object
  }

  // Adds the object an item or a component names, and everything in it.
  place(placement, outer, depth, group) {
    if (depth > MAX_DEPTH || ++this.placed > MAX_PLACED) throw new Error("Too many objects")

    const object = this.object(placement)
    const matrix = new Matrix4().multiplyMatrices(outer, placement.transform)
    if (object.components) {
      for (const component of object.components) this.place(component, matrix, depth + 1, group)
    } else {
      this.triangles += object.triangles
      if (this.triangles > MAX_TRIANGLES) throw new Error("Too many triangles")

      const mesh = new Mesh(object.geometry, object.material)
      // As it is: taken apart into a turn and a size, a slanted one would
      // come out straight.
      mesh.matrix.copy(matrix)
      mesh.matrixAutoUpdate = false
      mesh.matrixWorldNeedsUpdate = true
      group.add(mesh)
    }
  }

  // Each triangle has corners of its own, so its edges stay sharp. A part can
  // have a million of them, so nothing is made for each one along the way.
  shape(element, mesh, colorGroups) {
    const vertices = children(child(mesh, "vertices"), "vertex")
    const corners = new Float32Array(vertices.length * 3)
    vertices.forEach((vertex, index) => {
      corners[index * 3] = number(vertex, "x")
      corners[index * 3 + 1] = number(vertex, "y")
      corners[index * 3 + 2] = number(vertex, "z")
    })

    const triangles = children(child(mesh, "triangles"), "triangle")
    if (triangles.length === 0) throw new Error("A mesh without triangles")

    const positions = new Float32Array(triangles.length * 9)
    triangles.forEach((triangle, index) => {
      for (let at = 0; at < 3; at++) {
        const corner = number(triangle, CORNERS[at])
        if (!Number.isInteger(corner) || corner < 0 || corner >= vertices.length) throw new Error("No such corner")

        for (let axis = 0; axis < 3; axis++) positions[index * 9 + at * 3 + axis] = corners[corner * 3 + axis]
      }
    })
    const colors = colorGroups.size > 0 ? this.cornerColors(element, triangles, colorGroups) : null

    const geometry = new BufferGeometry()
    geometry.setAttribute("position", new BufferAttribute(positions, 3))
    if (colors) geometry.setAttribute("color", new BufferAttribute(colors, 3))
    geometry.computeVertexNormals()
    const material = new MeshStandardMaterial({ color: colors ? "#ffffff" : this.color, vertexColors: Boolean(colors), roughness: 0.7 })
    return { geometry, material, triangles: triangles.length }
  }

  // A color for each corner, or null when the part has none of its own.
  cornerColors(element, triangles, colorGroups) {
    const plain = new Color(this.color)
    const objectGroup = element.getAttribute("pid")
    const objectColor = element.getAttribute("pindex")
    let colors = null
    triangles.forEach((triangle, index) => {
      const group = colorGroups.get(triangle.getAttribute("pid") ?? objectGroup)
      if (!group) return

      // A triangle's own color, else its object's. The second and third
      // corners are the first's when they don't say.
      const first = triangle.getAttribute("p1") ?? objectColor
      for (let at = 0; at < 3; at++) {
        const color = group[triangle.getAttribute(COLORS[at]) ?? first]
        if (!color) continue

        if (!colors) {
          colors = new Float32Array(triangles.length * 9)
          for (let start = 0; start < colors.length; start += 3) plain.toArray(colors, start)
        }
        color.toArray(colors, index * 9 + at * 3)
      }
    })
    return colors
  }
}

// The zip, unpacked one file at a time as it's asked for.
class Archive {
  constructor(buffer) {
    this.bytes = new Uint8Array(buffer)
    this.left = { bytes: MAX_UNPACKED, tags: MAX_TAGS, attributes: MAX_ATTRIBUTES, lookups: MAX_LOOKUPS }
    this.entries = new Map()
    // Reads the listing only.
    this.list(({ name, size, originalSize }) => {
      const key = entryKey(name)
      if (key !== START && !key.endsWith(".model")) return false
      if (this.entries.has(key)) throw new Error("Two files with one name")

      // A file that isn't compressed is copied whole, whatever size it
      // claims. A compressed one gets only the room it claims, so one that
      // lies comes out cut off.
      this.entries.set(key, { name, bytes: Math.max(size, originalSize) })
      return false
    })
  }

  has(path) {
    return this.entries.has(path)
  }

  // A file's top element.
  xml(path) {
    const entry = this.entries.get(path)
    if (!entry) throw new Error(`No ${path}`)

    this.spend("bytes", entry.bytes)
    const bytes = this.list(({ name }) => name === entry.name)[entry.name]
    let tags = 0
    let attributes = 0
    for (let at = 0; at < bytes.length; at++) {
      if (bytes[at] === 0x3c) tags++
      else if (bytes[at] === 0x3d) attributes++
    }
    this.spend("tags", tags)
    this.spend("attributes", attributes)
    const text = decode(bytes)
    this.spend("lookups", tags * occurrences(text, "xmlns"))
    return parseXml(text)
  }

  list(filter) {
    return unzipSync(this.bytes, { filter })
  }

  spend(what, count) {
    this.left[what] -= count
    if (this.left[what] < 0) throw new Error(`Too many ${what}`)
  }
}

// Names in the file ignore case, and may start with a slash.
function entryKey(name) {
  return name.replaceAll("\\", "/").replace(/^\//, "").toLowerCase()
}

// The first bytes say which encoding; a model is UTF-8 or UTF-16.
function decode(bytes) {
  const encoding = bytes[0] === 0xff && bytes[1] === 0xfe ? "utf-16le" : bytes[0] === 0xfe && bytes[1] === 0xff ? "utf-16be" : "utf-8"
  return new TextDecoder(encoding).decode(bytes)
}

function occurrences(text, word) {
  let count = 0
  for (let at = text.indexOf(word); at !== -1; at = text.indexOf(word, at + word.length)) count++
  return count
}

function parseXml(text) {
  const page = new DOMParser().parseFromString(text, "application/xml")
  if (page.doctype || page.getElementsByTagName("parsererror").length > 0) throw new Error("Not readable")
  return page.documentElement
}

// Where an item or a component puts an object, and which.
function readPlacement(element, path) {
  // "p:path", whatever the file calls the namespace.
  const other = [ ...element.attributes ].find((attribute) => attribute.localName === "path")
  return { path: other ? entryKey(other.value) : path, id: element.getAttribute("objectid"), transform: readTransform(element.getAttribute("transform")) }
}

function children(element, name) {
  const found = []
  for (let one = element?.firstElementChild; one; one = one.nextElementSibling) {
    if (one.localName === name) found.push(one)
  }
  return found
}

function child(element, name) {
  return children(element, name)[0]
}

function number(element, attribute) {
  const value = parseFloat(element.getAttribute(attribute))
  if (!Number.isFinite(value)) throw new Error(`No ${attribute}`)
  return value
}

// "#RRGGBB", and maybe how solid it is, which isn't shown.
function readColor(text) {
  return /^#[0-9a-f]{6}/i.test(text || "") ? new Color(text.slice(0, 7)) : null
}

// Written a row at a time, for a point on the left; Matrix4 lists columns,
// for a point on the right, so the numbers go in as they come.
function readTransform(text) {
  if (text === null) return new Matrix4()
  if (text.length > MAX_TRANSFORM) throw new Error("Not a transform")

  const t = text.trim().split(/\s+/).map(Number)
  if (t.length !== 12 || !t.every(Number.isFinite)) throw new Error("Not a transform")
  return new Matrix4().fromArray([ t[0], t[1], t[2], 0, t[3], t[4], t[5], 0, t[6], t[7], t[8], 0, t[9], t[10], t[11], 1 ])
}
