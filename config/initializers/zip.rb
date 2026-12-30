# frozen_string_literal: true

# Entry names in the ZIPs this app writes (YearExport) are UTF-8 and say so
# (the language encoding flag), which is what Windows Explorer and macOS
# Finder need to show Japanese file names.
Zip.unicode_names = true
