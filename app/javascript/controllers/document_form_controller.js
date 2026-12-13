import { Controller } from "@hotwired/stimulus"

// 請求書・領収書 form: adds and removes line rows, and keeps the totals current.
// The arithmetic mirrors DocumentTotals (integer yen, 消費税 once per rate,
// rounded down); the server calculates again on save.
const RATES = { standard: 10, reduced: 8, exempt: null }
const WITHHOLDING_THRESHOLD = 1000000

export default class extends Controller {
  static targets = ["client", "issuedOn", "dueOn", "lines", "template", "taxInclusive", "withholding", "subtotal", "tax", "total", "withholdingTax", "due"]

  connect() {
    this.nextIndex = Date.now()
    // A due date that is what the client's 支払条件 gives is ours to keep in step.
    this.filledDueDate = this.hasDueOnTarget && this.dueOnTarget.value === this.dueDate() ? this.dueOnTarget.value : null
    this.update()
    // 複製 lands on the first quantity (autofocus), with its value selected to type over.
    const focused = this.element.querySelector("input[autofocus]")
    if (focused) { focused.focus(); focused.select() }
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
  }

  update() {
    const sums = { standard: 0, reduced: 0, exempt: 0 }
    this.linesTarget.querySelectorAll(".line-fields").forEach(row => {
      if (row.querySelector("[data-field='destroy']")?.checked) return

      // Quantities have two decimal places: work in hundredths so 1.15 × 100 is 115.
      const hundredths = Math.round(parseFloat(row.querySelector("[data-field='quantity']").value) * 100) || 0
      const price = parseInt(row.querySelector("[data-field='unitPrice']").value, 10) || 0
      sums[row.querySelector("[data-field='taxRate']").value] += Math.floor(hundredths * price / 100)
    })

    const inclusive = this.taxInclusiveTarget.checked
    let subtotal = 0, tax = 0, total = 0
    for (const [rate, percent] of Object.entries(RATES)) {
      const sum = sums[rate]
      const rateTax = percent === null ? 0 : Math.floor(inclusive ? sum * percent / (100 + percent) : sum * percent / 100)
      subtotal += inclusive ? sum - rateTax : sum
      tax += rateTax
      total += inclusive ? sum : sum + rateTax
    }

    let withholding = 0
    if (this.withholdingTarget.checked && subtotal > 0) {
      withholding = subtotal <= WITHHOLDING_THRESHOLD
        ? Math.floor(subtotal * 1021 / 10000)
        : Math.floor(WITHHOLDING_THRESHOLD * 1021 / 10000) + Math.floor((subtotal - WITHHOLDING_THRESHOLD) * 2042 / 10000)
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
