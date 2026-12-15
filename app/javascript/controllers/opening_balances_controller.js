import { Controller } from "@hotwired/stimulus"

// 期首残高: shows 元入金 (assets less liabilities) as the amounts are typed.
// For display only; the server works it out again when the form is saved.
export default class extends Controller {
  static targets = ["asset", "liability", "capital"]

  total() {
    const sum = (fields) => fields.reduce((total, field) => total + (parseInt(field.value, 10) || 0), 0)
    const capital = sum(this.assetTargets) - sum(this.liabilityTargets)
    this.capitalTarget.textContent = `${capital < 0 ? "-" : ""}¥${Math.abs(capital).toLocaleString("en-US")}`
  }
}
