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
// The file is treated as hostile: one that unpacks too large, or repeats its
// objects too often, is refused before it can hang the page.
const MAX_UNPACKED = 250 * 1024 * 1024
const MAX_PLACED = 20_000
const MAX_DEPTH = 16
const START = "_rels/.rels"
const MODEL_RELATIONSHIP = "http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"
const USUAL_MODEL = "3D/3dmodel.model"

export function parse3mf(buffer, color) {
  return new ThreeMf(buffer, color).build()
}

class ThreeMf {
  constructor(buffer, color) {
    this.files = unpack(buffer)
    this.color = color
    this.models = new Map()
    this.placed = 0
  }

  build() {
    const group = new Group()
    const root = this.rootPath()
    const build = child(this.model(root).element, "build")
    for (const item of children(build, "item")) this.place(item, root, new Matrix4(), 1, group)
    return group
  }

  rootPath() {
    const start = this.files.get(entryKey(START))
    const relationship = start && children(parseXml(start), "Relationship").find((element) => element.getAttribute("Type") === MODEL_RELATIONSHIP)
    return entryKey(relationship?.getAttribute("Target") || USUAL_MODEL)
  }

  // One of the file's models: its element, and its own objects and colors by
  // id.
  model(path) {
    if (!this.models.has(path)) {
      const bytes = this.files.get(path)
      if (!bytes) throw new Error(`No ${path}`)

      this.files.delete(path)
      const element = parseXml(bytes)
      if (element.localName !== "model") throw new Error("Not a model")
      if (element.getElementsByTagNameNS("*", "beamlattice").length > 0) throw new Error("A lattice isn't drawn")

      const model = { element, objects: new Map(), colors: new Map() }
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
      this.models.set(path, model)
    }
    return this.models.get(path)
  }

  // Adds the object an item or a component names, and everything in it.
  place(reference, path, outer, depth, group) {
    if (depth > MAX_DEPTH || ++this.placed > MAX_PLACED) throw new Error("Too many objects")

    // "p:path", whatever the file calls the namespace.
    const other = [ ...reference.attributes ].find((attribute) => attribute.localName === "path")
    const place = other ? entryKey(other.value) : path
    const model = this.model(place)
    const object = model.objects.get(reference.getAttribute("objectid"))
    if (!object) throw new Error("No such object")

    const matrix = new Matrix4().multiplyMatrices(outer, readTransform(reference.getAttribute("transform")))
    const components = child(object.element, "components")
    if (components) {
      for (const component of children(components, "component")) this.place(component, place, matrix, depth + 1, group)
    } else {
      object.shape ||= this.shape(object.element, model.colors)
      const mesh = new Mesh(object.shape.geometry, object.shape.material)
      // As it is: taken apart into a turn and a size, a slanted one would
      // come out straight.
      mesh.matrix.copy(matrix)
      mesh.matrixAutoUpdate = false
      mesh.matrixWorldNeedsUpdate = true
      group.add(mesh)
    }
  }

  // Each triangle has corners of its own, so its edges stay sharp.
  shape(element, colorGroups) {
    const mesh = child(element, "mesh")
    const corners = children(child(mesh, "vertices"), "vertex").map((vertex) => [ "x", "y", "z" ].map((axis) => number(vertex, axis)))
    const triangles = children(child(mesh, "triangles"), "triangle")
    const positions = new Float32Array(triangles.length * 9)
    const plain = new Color(this.color)
    let colors = null

    triangles.forEach((triangle, index) => {
      const group = colorGroups.get(triangle.getAttribute("pid") ?? element.getAttribute("pid"))
      // A triangle's own color, else its object's. The second and third
      // corners are the first's when they don't say.
      const first = triangle.getAttribute("p1") ?? element.getAttribute("pindex")
      for (let at = 0; at < 3; at++) {
        const corner = corners[number(triangle, `v${at + 1}`)]
        if (!corner) throw new Error("No such corner")

        positions.set(corner, index * 9 + at * 3)
        const color = group?.[triangle.getAttribute(`p${at + 1}`) ?? first]
        if (!color) continue

        if (!colors) {
          colors = new Float32Array(positions.length)
          for (let start = 0; start < colors.length; start += 3) plain.toArray(colors, start)
        }
        color.toArray(colors, index * 9 + at * 3)
      }
    })

    const geometry = new BufferGeometry()
    geometry.setAttribute("position", new BufferAttribute(positions, 3))
    if (colors) geometry.setAttribute("color", new BufferAttribute(colors, 3))
    geometry.computeVertexNormals()
    const material = new MeshStandardMaterial({ color: colors ? "#ffffff" : this.color, vertexColors: Boolean(colors), roughness: 0.7 })
    return { geometry, material }
  }
}

// The models and the list that names the first one, by name. Each gets only
// the room it says it needs, so one that lies about it comes out cut off.
function unpack(buffer) {
  let unpacked = 0
  const files = unzipSync(new Uint8Array(buffer), {
    filter: ({ name, originalSize }) => {
      const key = entryKey(name)
      if (key !== entryKey(START) && !key.endsWith(".model")) return false

      unpacked += originalSize
      if (unpacked > MAX_UNPACKED) throw new Error("Too large to unpack")
      return true
    }
  })
  return new Map(Object.entries(files).map(([ name, bytes ]) => [ entryKey(name), bytes ]))
}

// Names in the file ignore case, and may start with a slash.
function entryKey(name) {
  return name.replaceAll("\\", "/").replace(/^\//, "").toLowerCase()
}

function parseXml(bytes) {
  // Says which encoding by its first bytes; a model is UTF-8 or UTF-16.
  const encoding = bytes[0] === 0xff && bytes[1] === 0xfe ? "utf-16le" : bytes[0] === 0xfe && bytes[1] === 0xff ? "utf-16be" : "utf-8"
  const page = new DOMParser().parseFromString(new TextDecoder(encoding).decode(bytes), "application/xml")
  if (page.doctype || page.getElementsByTagName("parsererror").length > 0) throw new Error("Not readable")
  return page.documentElement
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

  const t = text.trim().split(/\s+/).map(Number)
  if (t.length !== 12 || !t.every(Number.isFinite)) throw new Error("Not a transform")
  return new Matrix4().fromArray([ t[0], t[1], t[2], 0, t[3], t[4], t[5], 0, t[6], t[7], t[8], 0, t[9], t[10], t[11], 1 ])
}
