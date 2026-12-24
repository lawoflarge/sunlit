const radians = Math.PI / 180;

// Inputs share a length unit. The marker lies on the shadow bearing, on level ground.
export function shadow({ height, distance, altitude, azimuth }) {
  if (![height, distance, altitude, azimuth].every(Number.isFinite)) return null;
  if (height < 0.01 || height > 1000 || distance < 0.01 || distance > 1000) return null;
  if (altitude < 0 || altitude > 90 || azimuth < 0 || azimuth > 360) return null;

  const edge = Math.atan2(height, distance) / radians;
  if (altitude === 0) return { length: null, bearing: null, edge };
  if (altitude === 90) return { length: 0, bearing: null, edge };
  return { length: height / Math.tan(altitude * radians), bearing: (azimuth + 180) % 360, edge };
}

function draw({ height, distance, altitude }, { length, bearing }) {
  const scene = document.getElementById("cross-section");
  const base = 103, ground = 213;
  const scale = Math.min(132 / height, 368 / distance);
  const top = ground - height * scale;
  const marker = base + distance * scale;
  const angle = altitude * radians;
  const end = base + (length ?? 0) * scale;
  const rayY = end <= 560 ? ground : top + (560 - base) * Math.tan(angle);
  const sunX = base - 65 * Math.cos(angle);
  const sunY = top - 65 * Math.sin(angle);
  scene.querySelector("#post").setAttribute("d", "M103 213 V" + top);
  scene.querySelector("#marker").setAttribute("transform", "translate(" + marker + " 213)");
  scene.querySelector("#sun").setAttribute("transform", "translate(" + sunX + " " + sunY + ")");
  scene.querySelector("#dusk").setAttribute("opacity", 1 - Math.sin(angle));
  const ray = scene.querySelector("#ray");
  ray.setAttribute("visibility", length === null ? "hidden" : "visible");
  ray.setAttribute("d", "M" + sunX + " " + sunY + " L" + Math.min(end, 560) + " " + rayY);
  scene.querySelector("#shade").setAttribute("x2", Math.min(end, 560));
  const arrow = scene.querySelector("#bearing");
  arrow.setAttribute("visibility", bearing === null ? "hidden" : "visible");
  arrow.setAttribute("transform", "rotate(" + (bearing ?? 0) + ")");
  document.getElementById("cropped").hidden = end <= 560;
}

// Accept full-width digits and decimal marks from Japanese keyboards without
// converting unrelated Unicode numbers or accepting thousands separators.
export function readAngleOrLength(input) {
  const text = input.trim().replace(/[０-９．，]/g, mark => mark.normalize("NFKC"));
  return /^\d{1,4}([.,]\d{1,2})?$/.test(text) ? Number(text.replace(",", ".")) : NaN;
}

function connect() {
  const controls = document.getElementById("plan-inputs");
  const results = document.getElementById("plan-results");
  const error = document.getElementById("plan-error");
  const slider = controls.elements.angle;
  const altitude = controls.elements.altitude;
  const format = new Intl.NumberFormat(document.documentElement.lang, { maximumFractionDigits: 2 });

  const read = name => readAngleOrLength(controls.elements[name].value);

  function update() {
    const inputs = { height: read("height"), distance: read("distance"),
                     altitude: read("altitude"), azimuth: read("azimuth") };
    const result = shadow(inputs);
    results.style.visibility = result ? "visible" : "hidden";
    error.hidden = !!result;
    if (inputs.altitude >= 0 && inputs.altitude <= 90) {
      slider.value = inputs.altitude;
      slider.setAttribute("aria-valuetext", format.format(inputs.altitude) + "°");
    }
    if (!result) return;
    const { length, bearing, edge } = result;
    const value = amount => (amount > 0 && amount < .005 ? "< " + format.format(.01) : format.format(amount)) + " " + controls.elements.units.value;
    results.querySelector("[data-reach]").textContent = length === null ? "—" : value(length);
    results.querySelector("[data-direction]").textContent = bearing === null ? "—" : format.format(bearing) + "°";
    results.querySelector("[data-edge]").textContent = edge < .005 ? "< " + format.format(.01) + "°"
      : edge > 89.995 ? "> " + format.format(89.99) + "°" : format.format(edge) + "°";

    const diff = length === null ? 0 : length - inputs.distance;
    let key;
    if (length === null) key = "horizon";
    else if (length === 0) key = "overhead";
    else if (Math.abs(diff) < 1e-9) key = "touch";
    else key = diff > 0 ? "past" : "short";
    const verdict = results.querySelector("#verdict");
    verdict.textContent = verdict.dataset[key].replace("{gap}", value(Math.abs(diff)));
    draw(inputs, result);
  }

  controls.addEventListener("submit", event => event.preventDefault());
  controls.addEventListener("input", event => {
    if (event.target === slider) altitude.value = format.format(slider.valueAsNumber);
    update();
  });
  for (const button of controls.querySelectorAll("[data-angle]")) {
    button.addEventListener("click", () => {
      altitude.value = button.dataset.angle;
      if (button.dataset.azimuth !== undefined) controls.elements.azimuth.value = button.dataset.azimuth;
      update();
    });
  }
  // A reset event fires before the browser restores the default values.
  controls.addEventListener("reset", () => setTimeout(update, 0));
  update();
  controls.hidden = false;
}

if (typeof document !== "undefined") connect();
