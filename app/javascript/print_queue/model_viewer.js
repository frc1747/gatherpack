import {
  AmbientLight, Box3, BufferAttribute, BufferGeometry, DirectionalLight, Group, Mesh, MeshStandardMaterial, OrbitControls, PerspectiveCamera, Scene, STLLoader, Vector3, WebGLRenderer
} from "three"
import { parse3mf } from "print_queue/three_mf"

// Shows an STL or 3MF file in 3D, to turn and zoom. Loaded by
// print_queue_preview_controller.js when someone asks for it.
//
//   const model = await readModel(buffer, "stl")   // fails when it can't be shown
//   const viewer = new ModelViewer(element, model)   // so does this
//   viewer.dispose()
//
const COLOR = "#5b9bd5"
const FIELD_OF_VIEW = 40
const TURN = Math.PI * 2
// As PrintQueue::PartSize::Stl reads them.
const STL_HEADER = 84
const STL_TRIANGLE = 50
const MAX_LINE = 1024
const VERTEX = /^\s*vertex\s+(\S+)\s+(\S+)\s+(\S+)\s*$/i

export async function readModel(buffer, type) {
  return type === "3mf" ? parse3mf(buffer, COLOR) : parseStl(buffer)
}

export class ModelViewer {
  constructor(element, model) {
    this.element = element
    this.scene = new Scene()
    this.model = model
    try {
      // Turned about its middle, where frameModel puts it.
      this.turned = new Group().add(this.model)
      this.scene.add(this.turned)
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
    this.drag?.abort()
    this.scene.traverse((object) => {
      object.geometry?.dispose()
      object.material?.dispose()
    })
    this.scene.clear()
    if (this.renderer) {
      this.renderer.dispose()
      this.renderer.forceContextLoss()
      this.renderer.domElement.remove()
    }
    this.renderer = this.controls = this.model = this.turned = null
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
    // They zoom and move. Turning is turnByDragging's: theirs stops looking
    // straight down or up, and never tips a part over.
    this.controls.enableRotate = false
    // Drawn only when something moves, to spare a phone's battery.
    this.controls.addEventListener("change", () => this.draw())
    this.turnByDragging(this.renderer.domElement)
  }

  // Dragging turns the part whichever way it's dragged, without end: across
  // about the screen's upright, up or down about its level. The view's height
  // is a full turn. A second finger zooms and moves it instead.
  turnByDragging(canvas) {
    this.drag = new AbortController()
    const { signal } = this.drag
    const fingers = new Set()
    let last = null
    canvas.addEventListener("pointerdown", (event) => {
      fingers.add(event.pointerId)
      const turns = fingers.size === 1 && event.button === 0 && !event.ctrlKey && !event.metaKey && !event.shiftKey
      last = turns ? { x: event.clientX, y: event.clientY } : null
    }, { signal })
    canvas.addEventListener("pointermove", (event) => {
      if (!last || !fingers.has(event.pointerId)) return

      const perPixel = TURN / canvas.clientHeight
      this.turn((event.clientX - last.x) * perPixel, (event.clientY - last.y) * perPixel)
      last = { x: event.clientX, y: event.clientY }
    }, { signal })
    for (const name of [ "pointerup", "pointercancel" ]) {
      canvas.addEventListener(name, (event) => {
        fingers.delete(event.pointerId)
        last = null
      }, { signal })
    }
  }

  turn(across, down) {
    const upright = new Vector3(0, 1, 0).applyQuaternion(this.camera.quaternion)
    const level = new Vector3(1, 0, 0).applyQuaternion(this.camera.quaternion)
    this.turned.rotateOnWorldAxis(upright, across)
    this.turned.rotateOnWorldAxis(level, down)
    this.draw()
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
  const geometry = binaryStl(buffer) ? new STLLoader().parse(buffer) : parseTextStl(buffer)
  // Worked out from the corners: many files leave them blank or wrong.
  geometry.computeVertexNormals()
  return new Mesh(geometry, new MeshStandardMaterial({ color: COLOR, roughness: 0.7 }))
}

// By its length: many binary files start with "solid" too, and a text one may
// start with "SOLID" or a space.
function binaryStl(buffer) {
  return buffer.byteLength >= STL_HEADER && buffer.byteLength === STL_HEADER + STL_TRIANGLE * new DataView(buffer).getUint32(80, true)
}

// three.js reads text only in lower case, and looks through the whole file for
// the end of each triangle, so one with many that don't end would hang the page.
function parseTextStl(buffer) {
  const text = new TextDecoder().decode(buffer)
  const positions = []
  for (let start = 0, end; start < text.length; start = end + 1) {
    end = text.indexOf("\n", start)
    if (end === -1) end = text.length
    if (end - start >= MAX_LINE) throw new Error("A line is too long")

    const corner = VERTEX.exec(text.slice(start, end))
    if (corner) positions.push(Number(corner[1]), Number(corner[2]), Number(corner[3]))
  }
  if (positions.length % 9 !== 0 || !positions.every(Number.isFinite)) throw new Error("Not whole triangles")

  return new BufferGeometry().setAttribute("position", new BufferAttribute(new Float32Array(positions), 3))
}
