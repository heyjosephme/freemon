import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["lines", "template", "balance"]
  // What the balance line says, written by the view in the page's language,
  // with %{debits} and %{credits} where the totals go.
  static values = { hint: String, balanced: String, unbalanced: String }

  lineIndex = 0

  connect() {
    this.lineIndex = this.linesTarget.querySelectorAll(".line-fields").length
    this.updateBalance()
  }

  addLine() {
    const template = this.templateTarget.innerHTML
    const html = template.replaceAll("NEW_IDX", String(this.lineIndex++))
    this.linesTarget.insertAdjacentHTML("beforeend", html)
    this.updateBalance()
  }

  removeLine(event) {
    const line = event.target.closest(".line-fields")
    const destroyField = line.querySelector("input[name*='_destroy']")
    if (destroyField) {
      destroyField.value = "1"
      line.style.display = "none"
    } else {
      line.remove()
    }
    this.updateBalance()
  }

  updateBalance() {
    let debits = 0
    let credits = 0

    this.linesTarget.querySelectorAll(".line-fields").forEach(line => {
      if (line.style.display === "none") return

      const sideSelect = line.querySelector("select[name*='[side]']")
      const amountInput = line.querySelector("input[name*='[amount]'], input[type='number']")
      if (!sideSelect || !amountInput) return

      const amount = parseInt(amountInput.value) || 0
      if (sideSelect.value === "debit") {
        debits += amount
      } else {
        credits += amount
      }
    })

    const balanced = debits === credits && debits > 0
    const format = (n) => "¥" + n.toLocaleString()

    const fill = (text) => text.replace("%{debits}", format(debits)).replace("%{credits}", format(credits))

    if (balanced) {
      this.showBalance(fill(this.balancedValue), "text-positive")
    } else if (debits > 0 || credits > 0) {
      this.showBalance(fill(this.unbalancedValue), "text-negative")
    } else {
      this.showBalance(this.hintValue, "text-muted")
    }
  }

  showBalance(text, color) {
    const line = document.createElement("span")
    line.className = color
    line.textContent = text
    this.balanceTarget.replaceChildren(line)
  }
}
