# frozen_string_literal: true

class ClientsController < ApplicationController
  before_action :set_client, only: [ :edit, :update, :destroy ]

  def index
    render Views::Clients::Index.new(clients: Current.book.clients.ordered)
  end

  def new
    render Views::Clients::New.new(client: Current.book.clients.new)
  end

  def create
    @client = Current.book.clients.new(client_params)
    if @client.save
      redirect_to clients_path, notice: "取引先を追加しました。"
    else
      render Views::Clients::New.new(client: @client), status: :unprocessable_entity
    end
  end

  def edit
    render Views::Clients::Edit.new(client: @client)
  end

  def update
    if @client.update(client_params)
      redirect_to clients_path, notice: "取引先を更新しました。"
    else
      render Views::Clients::Edit.new(client: @client), status: :unprocessable_entity
    end
  end

  # A client with documents stays, so those documents keep their client.
  def destroy
    if @client.destroy
      redirect_to clients_path, notice: "取引先を削除しました。"
    else
      redirect_to clients_path, alert: "「#{@client.name}」宛ての請求書・領収書があるため削除できません。"
    end
  end

  private

  def set_client
    @client = Current.book.clients.find(params[:id])
  end

  def client_params
    params.expect(client: [ :name, :honorific, :payment_terms, :postal_code, :address, :notes ])
  end
end
