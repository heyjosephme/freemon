# frozen_string_literal: true

require "test_helper"

class Freemon::DesignTokensTest < ActiveSupport::TestCase
  Tokens = Freemon::DesignTokens

  test "the stylesheet Tailwind reads is what the JSON says" do
    assert_not Tokens.stale?, "app/assets/tailwind/tokens.css is out of date: run bin/rails tokens:build"
  end

  test "a reference is followed to its value" do
    assert_equal "#FAFAF8", Tokens.color("background.canvas")
    assert_equal "#315E7D", Tokens.color("dataviz.4") # through status.information.foreground
    assert_equal 600, Tokens.value("typography.heading-page.weight")
    assert_raises(KeyError) { Tokens.value("primitive.color.brand.teal") }
  end

  test "every reference in the file points at a token" do
    references = File.read(Tokens::SOURCE).scan(/"\{([^{}"]+)\}"/).flatten.uniq
    assert_operator references.size, :>, 20
    references.each { |path| assert Tokens.value(path), path }
  end

  test "every role points at a semantic token, and every type step at a role of the scale" do
    Tokens.groups("role.color").each { |role, semantic| assert_match(/\A#\h{6}\z/, Tokens.color(semantic), role) }
    Tokens.groups("role.textStep").each_value { |role| assert Tokens.fetch("typography.#{role}") }
  end

  # docs/DESIGN_SYSTEM.md §6.2: neither language falls back to the other's font.
  test "each language's stack is Inter, then its own font, and never the other language's" do
    assert_equal [ "Inter", "system-ui", "sans-serif" ], Tokens.font_stack("en")
    assert_equal [ "Inter", "Noto Sans JP" ], Tokens.font_stack("ja").first(2)
    assert_equal [ "Inter", "Noto Sans SC" ], Tokens.font_stack("zh-CN").first(2)
    assert_empty Tokens.font_stack("ja").grep(/SC|YaHei/)
    assert_empty Tokens.font_stack("zh-CN").grep(/JP|Hiragino|Yu Gothic/)
    assert_equal I18n.available_locales.map(&:to_s).sort, Tokens.font_locales.sort
  end

  test "the fonts the stacks start with are the ones the app serves" do
    served = Rails.root.glob("vendor/assets/fonts/*.css").flat_map { |css| css.read.scan(/font-family: "([^"]+)"/).flatten }.uniq
    assert_equal Tokens.groups("primitive.font.family").values.sort, served.sort
  end

  # The spec's own values for this pair give 4.37:1, short of AA for body-size
  # text. Until the spec changes one of them, text-subtle isn't set on
  # bg-sunken at body size; the second test keeps the number honest.
  KNOWN_SHORTFALL = [ "foreground.muted", "background.subtle" ].freeze

  test "the one pair that falls short of AA is still the known one" do
    ratio = contrast(Tokens.color(KNOWN_SHORTFALL.first), Tokens.color(KNOWN_SHORTFALL.last))
    assert_in_delta 4.37, ratio, 0.01
    assert_operator ratio, :>=, 3, "large text still passes"
  end

  # WCAG 2.2 AA (§5.6): text 4.5:1 on every surface it is set on.
  test "text colours pass AA on the surfaces they are used on" do
    surfaces = %w[background.canvas background.surface background.subtle]
    text = %w[foreground.primary foreground.secondary foreground.muted action.primary.default
              status.success.foreground status.warning.foreground status.error.foreground status.information.foreground]
    (text.product(surfaces) - [ KNOWN_SHORTFALL ]).each do |foreground, background|
      assert_contrast 4.5, foreground, background
    end

    %w[success warning error information].each do |state|
      assert_contrast 4.5, "status.#{state}.foreground", "status.#{state}.background"
    end
    assert_contrast 4.5, "action.primary.foreground", "action.primary.default"
    assert_contrast 4.5, "action.primary.foreground", "action.primary.hover"
    assert_contrast 4.5, "action.primary.default", "action.selected.background"
    assert_contrast 4.5, "foreground.primary", "background.brand"
  end

  # Non-text (§5.6): the focus ring against what it is drawn on.
  test "the focus ring stands out from every surface" do
    %w[background.canvas background.surface background.subtle action.selected.background].each do |surface|
      assert_contrast 3, "focus.ring", surface
    end
  end

  private

  def assert_contrast(minimum, foreground, background)
    ratio = contrast(Tokens.color(foreground), Tokens.color(background))
    assert_operator ratio, :>=, minimum, "#{foreground} on #{background} is #{ratio.round(2)}:1"
  end

  def contrast(one, other)
    lighter, darker = [ luminance(one), luminance(other) ].sort.reverse
    (lighter + 0.05) / (darker + 0.05)
  end

  def luminance(hex)
    red, green, blue = hex.delete_prefix("#").scan(/../).map do |pair|
      channel = pair.hex / 255.0
      channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055)**2.4
    end
    0.2126 * red + 0.7152 * green + 0.0722 * blue
  end
end
