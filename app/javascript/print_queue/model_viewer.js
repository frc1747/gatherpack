import {
  AmbientLight, Box3, DirectionalLight, Mesh, MeshStandardMaterial, Object3D, OrbitControls, PerspectiveCamera, Scene, STLLoader,
  ThreeMFLoader, Vector3, WebGLRenderer, unzipSync
} from "three"

// Shows an STL or 3MF file in 3D, to turn and zoom. Loaded by
// print_queue_preview_controller.js when someone asks for it.
//
//   const viewer = new ModelViewer(element, buffer, "stl")   // throws when it can't be shown
//   viewer.dispose()
//
// The file is treated as hostile: a 3MF that unpacks too large, or repeats
// its objects too often, is refused before it can hang the page.
const MAX_UNPACKED = 250 * 1024 * 1024
const MAX_OBJECTS = 20_000
const COLOR = 0x5b9bd5
// What the 3MF loader calls the material of a mesh with none of its own.
const NO_MATERIAL = "__DEFAULT"
const FIELD_OF_VIEW = 40

export class ModelViewer {
  constructor(element, buffer, type) {
    this.element = element
    this.scene = new Scene()
    try {
      this.model = type === "3mf" ? parse3mf(buffer) : parseStl(buffer)
      this.scene.add(this.model)
      this.renderer = new WebGLRenderer({ antialias: true, alpha: true })
      this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2))
      this.frameModel()
      element.append(this.renderer.domElement)
      this.resizes = new ResizeObserver(() => this.resize())
      this.resizes.observe(element)
      this.resize()
    } catch (error) {
      this.dispose()
      throw error
    }
  }

  // Everything on the graphics card goes too: a browser keeps only a few
  // canvases like this one at a time.
  dispose() {
    this.resizes?.disconnect()
    this.controls?.dispose()
    this.scene.traverse((object) => {
      object.geometry?.dispose()
      ;[ object.material ].flat().forEach((material) => {
        material?.map?.dispose()
        material?.dispose()
      })
    })
    this.scene.clear()
    if (this.renderer) {
      this.renderer.dispose()
      this.renderer.forceContextLoss()
      this.renderer.domElement.remove()
    }
    this.renderer = this.controls = this.model = null
  }

  // Looks at the whole model from the front, a little to the right and above,
  // with up as the printer has it (Z).
  frameModel() {
    const box = new Box3().setFromObject(this.model)
    const size = box.getSize(new Vector3()).length()
    if (box.isEmpty() || !Number.isFinite(size) || size === 0) throw new Error("Nothing to show")

    this.model.position.sub(box.getCenter(new Vector3()))
    this.camera = new PerspectiveCamera(FIELD_OF_VIEW, 1, size / 100, size * 20)
    this.camera.up.set(0, 0, 1)
    this.camera.position.set(0.6, -1.1, 0.8).setLength(size / 2 / Math.sin(this.narrowestAngle()))
    this.scene.add(new AmbientLight(0xffffff, 1.2), this.camera)
    // On the camera, so the side that's looked at is always lit.
    const light = new DirectionalLight(0xffffff, 2.5)
    light.position.set(-0.5, 0.8, 1)
    this.camera.add(light)

    this.controls = new OrbitControls(this.camera, this.renderer.domElement)
    this.controls.minDistance = size / 20
    this.controls.maxDistance = size * 8
    // Drawn only when something moves, to spare a phone's battery.
    this.controls.addEventListener("change", () => this.draw())
  }

  // Half the angle seen across the narrower way: a phone is taller than wide.
  narrowestAngle() {
    const up = (FIELD_OF_VIEW / 2) * (Math.PI / 180)
    const { clientWidth, clientHeight } = this.element
    return Math.min(up, Math.atan(Math.tan(up) * (clientWidth / clientHeight || 1)))
  }

  resize() {
    const { clientWidth: width, clientHeight: height } = this.element
    if (!this.renderer || !width || !height) return

    this.camera.aspect = width / height
    this.camera.updateProjectionMatrix()
    this.renderer.setSize(width, height)
    this.draw()
  }

  draw() {
    this.renderer?.render(this.scene, this.camera)
  }
}

function parseStl(buffer) {
  const geometry = new STLLoader().parse(buffer)
  // Worked out from the corners: many files leave them blank or wrong.
  geometry.computeVertexNormals()
  return new Mesh(geometry, new MeshStandardMaterial({ color: COLOR, roughness: 0.7 }))
}

function parse3mf(buffer) {
  let unpacked = 0
  // Adds up the sizes and unpacks nothing. A file that lies about them fails
  // to unpack, as each one gets only the room it asked for.
  unzipSync(new Uint8Array(buffer), {
    filter: ({ originalSize }) => {
      unpacked += originalSize
      return false
    }
  })
  if (unpacked > MAX_UNPACKED) throw new Error("Too large to unpack")

  const group = withFewObjects(() => new ThreeMFLoader().parse(buffer))
  group.traverse(({ material }) => {
    if (material?.name === NO_MATERIAL) material.color.set(COLOR)
  })
  return group
}

// The loader copies an object each time it's used, so a few that use each
// other twice over could become billions. This counts the copies.
function withFewObjects(work) {
  const copy = Object3D.prototype.copy
  let count = 0
  Object3D.prototype.copy = function (...args) {
    if (++count > MAX_OBJECTS) throw new Error("Too many objects")
    return copy.apply(this, args)
  }
  try {
    return work()
  } finally {
    Object3D.prototype.copy = copy
  }
}
