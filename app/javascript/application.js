// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"

// Every form says which book its page was showing (<body data-book>), so the
// server can refuse one sent from a tab left behind on another book.
document.addEventListener("submit", (event) => {
  const form = event.target
  const book = document.body.dataset.book
  if (!book || form.method.toLowerCase() === "get" || form.querySelector("input[name=_book]")) return

  const input = document.createElement("input")
  input.type = "hidden"
  input.name = "_book"
  input.value = book
  form.append(input)
}, true)
