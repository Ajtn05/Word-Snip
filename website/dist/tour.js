// Reveal alt text only if an image fails to load, preventing flash while loading.
document.addEventListener("error", event => {
  if (event.target instanceof HTMLImageElement) event.target.classList.add("failed");
}, true);

// Interactive tour accordions and formatting switcher; leave all items visible without JS.
for (const tour of document.querySelectorAll(".tour")) {
  const choices = [...tour.querySelectorAll("button[aria-controls]")];
  if (!choices.length) continue;

  const select = active => {
    for (const choice of choices) {
      const selected = choice === active;
      const id = choice.getAttribute("aria-controls");
      choice.setAttribute("aria-pressed", String(selected));
      const panel = document.getElementById(id);
      if (panel) panel.hidden = !selected;

      const description = tour.querySelector(`.questions [data-for="${id}"]`);
      if (description) description.hidden = !selected;

      const compareOut = tour.querySelector(`.compare-output[data-for="${id}"]`);
      if (compareOut) compareOut.classList.toggle("is-inactive", !selected);
    }
  };

  for (const choice of choices) {
    choice.addEventListener("click", () => select(choice));
  }
  select(tour.querySelector('[aria-pressed="true"]') || choices[0]);
  tour.classList.add("interactive");
}

// Play each sticker and closing chat arrival once when scrolled into view.
if ("IntersectionObserver" in window) {
  const arrival = new IntersectionObserver(entries => {
    for (const { target, isIntersecting } of entries) {
      if (!isIntersecting) continue;
      target.classList.add("arrived");
      arrival.unobserve(target);
    }
  }, { threshold: .25 });
  document.querySelectorAll(".stage, .snip-collage").forEach(el => arrival.observe(el));
}

// Accessible lightbox modal for all .shot screenshots (including the Settings link).
const viewer = document.getElementById("viewer");
const detail = viewer.querySelector(".viewer-image");
const zoom = viewer.querySelector("#zoom");

function setZoom(large) {
  detail.classList.toggle("zoomed", large);
  zoom.setAttribute("aria-pressed", String(large));
  zoom.textContent = large ? "Fit to screen" : "Zoom in";
  detail.scrollTo(0, 0);
}

if (viewer.showModal) {
  for (const link of document.querySelectorAll(".shot")) {
    link.setAttribute("aria-haspopup", "dialog");
    link.addEventListener("click", event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      const inlineImg = link.querySelector("img");
      let img;
      if (inlineImg) {
        img = inlineImg.cloneNode();
      } else {
        img = document.createElement("img");
        img.src = link.getAttribute("href");
        img.alt = link.textContent.trim();
      }
      detail.replaceChildren(img);
      setZoom(false);
      viewer.showModal();
    });
  }
  zoom.addEventListener("click", () => setZoom(!detail.classList.contains("zoomed")));
  detail.addEventListener("click", event => {
    const image = detail.firstElementChild;
    if (!image) return;
    const x = event.offsetX / image.clientWidth;
    const y = event.offsetY / image.clientHeight;
    zoom.click();
    if (detail.classList.contains("zoomed")) {
      detail.scrollTo(
        x * image.clientWidth - detail.clientWidth / 2,
        y * image.clientHeight - detail.clientHeight / 2
      );
    }
  });
  viewer.querySelector("#close-viewer").addEventListener("click", () => viewer.close());
  viewer.addEventListener("click", event => {
    if (event.target === viewer) viewer.close();
  });
}
