import { Controller } from "@hotwired/stimulus"

// 請求書・領収書 form: adds and removes line rows, keeps the totals current,
// fills 支払期限 from the client's 支払条件, and shows the PDF beside the form.
// The arithmetic mirrors DocumentTotals (integer yen, 消費税 once per rate,
// rounded down); the server calculates again on save.
//
// The preview is the real PDF from documents#preview, which saves nothing. It
// is asked for 500 ms after the last change, never per keystroke, and a
// request still in flight is cancelled when a newer one starts.
//
// The tax rates and the 源泉徴収 rule come from the server (DocumentLine::RATES and
// TaxRules), so they are written in one place.
const PREVIEW_DELAY = 500
const PREVIEW_RETRY = 5000 // after the server says "too many requests"
// Chrome, Edge and Firefox hide the viewer's toolbar for this; Safari ignores it.
const VIEWER_OPTIONS = "#toolbar=0&navpanes=0&view=FitH"

export default class extends Controller {
  // previewFailed: what the pane says when the preview can't be fetched, in the page's language.
  // taxRates: percent by line rate (null for 対象外); withholding: threshold and basis points.
  static values = { previewUrl: String, previewFailed: String, taxRates: Object, withholding: Object }
  static targets = ["form", "preview", "frame", "hint", "client", "issuedOn", "dueOn", "lines", "template", "taxInclusive", "withholding", "subtotal", "tax", "total", "withholdingTax", "due"]

  connect() {
    this.nextIndex = Date.now()
    // A due date that is what the client's 支払条件 gives is ours to keep in step.
    this.filledDueDate = this.hasDueOnTarget && this.dueOnTarget.value === this.dueDate() ? this.dueOnTarget.value : null
    this.update()
    // 複製 lands on the first quantity (autofocus), with its value selected to type over.
    const focused = this.element.querySelector("input[autofocus]")
    if (focused) { focused.focus(); focused.select() }

    if (this.hasPreviewTarget) {
      this.previewTarget.hidden = false
      this.element.dataset.preview = "on"
      this.refreshPreview()
    }
  }

  disconnect() {
    clearTimeout(this.previewTimer)
    this.previewRequest?.abort()
    this.frameTargets.forEach(frame => this.release(frame))
  }

  schedulePreview(delay = PREVIEW_DELAY) {
    if (!this.hasPreviewTarget) return
    clearTimeout(this.previewTimer)
    this.previewTimer = setTimeout(() => this.refreshPreview(), Number.isFinite(delay) ? delay : PREVIEW_DELAY)
  }

  async refreshPreview() {
    if (this.previewTarget.offsetParent === null) return // not shown at this width

    this.previewRequest?.abort()
    const request = this.previewRequest = new AbortController()
    const body = new FormData(this.formTarget)
    body.delete("_method") // the edit form's PATCH; the preview is always a POST

    try {
      const response = await fetch(this.previewUrlValue, {
        method: "POST", body, signal: request.signal, credentials: "same-origin",
        headers: { "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content || "", "Accept": "application/pdf" }
      })
      if (response.ok) this.showPdf(await response.blob(), request)
      else if (response.status === 422) this.showHint(await response.text())
      else if (response.status === 429) this.schedulePreview(PREVIEW_RETRY) // keep what's shown, try again shortly
      else this.showHint(this.previewFailedValue)
    } catch (error) {
      if (error.name !== "AbortError") this.showHint(this.previewFailedValue)
    }
  }

  // Loads the PDF in the frame underneath and brings it to the front once it
  // has loaded, so the pane doesn't flash empty between versions.
  showPdf(blob, request) {
    if (request.signal.aborted) return
    const current = this.frameTargets.find(frame => frame.dataset.front) || this.frameTargets[0]
    const next = this.frameTargets.find(frame => frame !== current)
    const url = URL.createObjectURL(blob)

    this.release(next)
    next.dataset.url = url
    next.addEventListener("load", () => {
      if (next.dataset.url !== url) return // a newer one took this frame
      next.style.visibility = "visible"
      next.style.zIndex = "1"
      next.dataset.front = "true"
      current.style.zIndex = "0"
      delete current.dataset.front
      this.hintTarget.hidden = true
      this.previewTarget.dataset.state = "pdf"
      this.previewTarget.dataset.renders = String(Number(this.previewTarget.dataset.renders || 0) + 1)
      // The viewer paints a moment after load; drop the old one once it's covered.
      setTimeout(() => { if (!current.dataset.front) { current.style.visibility = "hidden"; this.release(current) } }, 200)
    }, { once: true })
    next.src = url + VIEWER_OPTIONS
  }

  showHint(text) {
    this.frameTargets.forEach(frame => {
      frame.style.visibility = "hidden"
      delete frame.dataset.front
    })
    this.hintTarget.textContent = text
    this.hintTarget.hidden = false
    this.previewTarget.dataset.state = "hint"
  }

  release(frame) {
    if (frame.dataset.url) URL.revokeObjectURL(frame.dataset.url)
    delete frame.dataset.url
  }

  // 支払期限 from the chosen client's 支払条件 and the issue date (the rules of
  // Client#due_date_for). Only while the field is empty or still holds what
  // was filled in here: a date the user typed is never replaced.
  fillDueDate() {
    if (!this.hasDueOnTarget) return
    const due = this.dueDate()
    const field = this.dueOnTarget
    if (!due || (field.value && field.value !== this.filledDueDate)) return

    field.value = due
    this.filledDueDate = due
    field.dispatchEvent(new Event("input", { bubbles: true }))
  }

  dueDate() {
    const terms = this.clientTarget.selectedOptions[0]?.dataset.paymentTerms
    const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(this.issuedOnTarget.value)
    if (!terms || !match) return null

    const [year, month, day] = match.slice(1).map(Number)
    // Day 0 of a month is the last day of the one before it.
    const date = {
      end_of_month: () => new Date(Date.UTC(year, month, 0)),
      end_of_next_month: () => new Date(Date.UTC(year, month + 1, 0)),
      end_of_month_after_next: () => new Date(Date.UTC(year, month + 2, 0)),
      net_30: () => new Date(Date.UTC(year, month - 1, day + 30))
    }[terms]
    return date ? date().toISOString().slice(0, 10) : null
  }

  addLine() {
    const html = this.templateTarget.innerHTML.replaceAll("NEW_IDX", String(this.nextIndex++))
    this.linesTarget.insertAdjacentHTML("beforeend", html)
    this.linesTarget.lastElementChild.querySelector("input[type='text']")?.focus()
    this.update()
  }

  removeLine(event) {
    event.target.closest(".line-fields").remove()
    this.update()
    this.schedulePreview()
  }

  update() {
    const sums = Object.fromEntries(Object.keys(this.taxRatesValue).map((rate) => [rate, 0]))
    this.linesTarget.querySelectorAll(".line-fields").forEach(row => {
      if (row.querySelector("[data-field='destroy']")?.checked) return

      // Quantities have two decimal places: work in hundredths so 1.15 × 100 is 115.
      const hundredths = Math.round(parseFloat(row.querySelector("[data-field='quantity']").value) * 100) || 0
      const price = parseInt(row.querySelector("[data-field='unitPrice']").value, 10) || 0
      sums[row.querySelector("[data-field='taxRate']").value] += Math.floor(hundredths * price / 100)
    })

    const inclusive = this.taxInclusiveTarget.checked
    let subtotal = 0, tax = 0, total = 0
    for (const [rate, percent] of Object.entries(this.taxRatesValue)) {
      const sum = sums[rate]
      const rateTax = percent === null ? 0 : Math.floor(inclusive ? sum * percent / (100 + percent) : sum * percent / 100)
      subtotal += inclusive ? sum - rateTax : sum
      tax += rateTax
      total += inclusive ? sum : sum + rateTax
    }

    let withholding = 0
    if (this.withholdingTarget.checked && subtotal > 0) {
      const { threshold, basisPoints, upperBasisPoints } = this.withholdingValue
      withholding = subtotal <= threshold
        ? Math.floor(subtotal * basisPoints / 10000)
        : Math.floor(threshold * basisPoints / 10000) + Math.floor((subtotal - threshold) * upperBasisPoints / 10000)
    }

    this.subtotalTarget.textContent = this.yen(subtotal)
    this.taxTarget.textContent = this.yen(tax)
    this.totalTarget.textContent = this.yen(total)
    this.withholdingTaxTarget.textContent = this.yen(-withholding)
    this.dueTarget.textContent = this.yen(total - withholding)
  }

  yen(amount) {
    return (amount < 0 ? "-" : "") + "¥" + Math.abs(amount).toLocaleString("ja-JP")
  }
}
