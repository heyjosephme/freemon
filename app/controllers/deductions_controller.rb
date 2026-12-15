# frozen_string_literal: true

class DeductionsController < ApplicationController
  before_action :set_fiscal_year
  before_action :set_deduction, only: [ :edit, :update, :destroy ]

  def index
    @deductions = @fiscal_year.deductions.order(:deduction_type)
    render Views::Deductions::Index.new(fiscal_year: @fiscal_year, deductions: @deductions,
                                        basic_deduction: IncomeTaxCalculator.new(@fiscal_year).calculate[:basic_deduction])
  end

  def new
    @deduction = @fiscal_year.deductions.build
    render Views::Deductions::New.new(fiscal_year: @fiscal_year, deduction: @deduction)
  end

  def create
    @deduction = @fiscal_year.deductions.build(deduction_params)
    if @deduction.save
      redirect_to fiscal_year_deductions_path(@fiscal_year), notice: t("flash.deductions.created")
    else
      render Views::Deductions::New.new(fiscal_year: @fiscal_year, deduction: @deduction), status: :unprocessable_entity
    end
  end

  def edit
    render Views::Deductions::Edit.new(fiscal_year: @fiscal_year, deduction: @deduction)
  end

  def update
    if @deduction.update(deduction_params)
      redirect_to fiscal_year_deductions_path(@fiscal_year), notice: t("flash.deductions.updated")
    else
      render Views::Deductions::Edit.new(fiscal_year: @fiscal_year, deduction: @deduction), status: :unprocessable_entity
    end
  end

  def destroy
    @deduction.destroy
    redirect_to fiscal_year_deductions_path(@fiscal_year), notice: t("flash.deductions.deleted")
  end

  private

  def set_fiscal_year
    @fiscal_year = Current.book.fiscal_years.find(params[:fiscal_year_id])
  end

  def set_deduction
    @deduction = @fiscal_year.deductions.find(params[:id])
  end

  def deduction_params
    params.expect(deduction: [ :deduction_type, :amount ])
  end
end
