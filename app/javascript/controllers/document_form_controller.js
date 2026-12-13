import { Controller } from "@hotwired/stimulus"

// 請求書・領収書 form: adds and removes line rows, and keeps the totals current.
// The arithmetic mirrors DocumentTotals (integer yen, 消費税 once per rate,
// rounded down); the server calculates again on save.
const RATES = { standard: 10, reduced: 8, exempt: null }
const WITHHOLDING_THRESHOLD = 1000000

export default class extends Controller {
  static targets = ["lines", "template", "taxInclusive", "withholding", "subtotal", "tax", "total", "withholdingTax", "due"]

  connect() {
    this.nextIndex = Date.now()
    this.update()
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
