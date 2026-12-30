Rails.application.routes.draw do
  root "fiscal_years#current"

  # Signing in and out, and password reset by email.
  resource :session, only: [ :new, :create, :destroy ]
  resources :passwords, param: :token, only: [ :new, :create, :edit, :update ]
  # Only while sign-up is open (OPEN_SIGNUP); otherwise both answer 404.
  get "sign_up", to: "registrations#new"
  post "sign_up", to: "registrations#create"
  # Only where mail is on (Freemon::Mail): the "check your inbox" page with its
  # resend button, and the link the mail carries. Opening the link (GET) shows
  # a button and changes nothing; the button (POST) verifies.
  resource :email_verification, only: [ :show, :create ]
  get "email_verification/:token", to: "email_verifications#confirm", as: :verify_email
  post "email_verification/:token", to: "email_verifications#verify"

  # アカウント設定: the signed-in user's name, language, password and address
  # (AccountSettingsController; `account` itself is 勘定科目's). Where mail is
  # on, a new address waits for the link sent to it: GET shows a button, POST
  # confirms.
  resource :account_settings, path: "account", controller: "account_settings", only: [ :show, :update ] do
    patch :password
    patch :email
    delete :email, action: :cancel_email
  end
  get "account/email/:token", to: "email_changes#show", as: :email_change
  post "account/email/:token", to: "email_changes#update"

  # The language switcher. It works before signing in and in the demo too.
  resource :locale, only: :update

  resources :fiscal_years do
    resource :salary_income, only: [ :show, :new, :create, :edit, :update, :destroy ]
    # Attached files are served here, to the book's owner, and nowhere else.
    resources :revenues, except: :show do
      # 入金済みにする: the sale was paid today.
      post :receive, on: :member
      resources :invoices, only: :show, controller: "revenue_invoices"
    end
    resources :expenses, except: :show do
      resources :receipts, only: :show, controller: "expense_receipts"
    end
    resources :deductions, except: :show
    resources :journal_entries, only: [ :index, :new, :create, :edit, :update, :destroy ]
    # 期首残高: only the book's earliest year has them; any other year's leads there.
    resource :opening_balances, only: [ :show, :update ]
    # データのダウンロード: the page (GET), and the ZIP itself (POST, so that a
    # prefetched link can never start building one).
    resource :export, only: [ :show, :create ]

    member do
      get :tax_summary
      get :journal
      get :general_ledger
      # Every account's page at once, for printing.
      get "general_ledger/all", action: :whole_ledger, as: :whole_ledger
      get :income_statement
      get :balance_sheet
      get :depreciation
      get :fixed_asset_tax

      # Analysis & planning
      get :cashflow
      get :tax_reserve
      get :tax_saving
    end
  end

  # 帳簿: a user's own books. 切り替え changes which one the session looks at.
  resources :books, only: [ :index, :new, :create, :edit, :update ] do
    post :switch, on: :member
    # The dashboard's one-time note about sales entered before 入金 was recorded.
    post :dismiss_received_notice, on: :member
  end

  # 使い方と書類: the documents kept beside the books. No book's data is on them.
  resources :manuals, only: [ :index, :show ], path: "manual"

  resources :accounts, only: [ :index, :new, :create, :edit, :update ] do
    # Its own history of code, name and type.
    get :history, on: :member
  end

  # The history behind the journal, by 伝票番号, which is the book's and not a
  # year's: an entry keeps its number when it moves year, and its history is
  # still here after it, its expense or its year was deleted. Digits only, so
  # that no number can be read as "deleted".
  get "journal/deleted", to: "journal_histories#deleted", as: :deleted_journal_entries
  get "journal/:number/history", to: "journal_histories#show", as: :journal_history, constraints: { number: /\d+/ }

  # 定期経費 span years, so they sit outside fiscal_years. The dashboard records
  # or skips one month's bill at a time, or all fixed-amount ones at once.
  resources :recurring_expenses, except: :show do
    member do
      post :record
      post :skip
    end
    post :record_all, on: :collection
  end

  # 事業者情報: the book's settings, with its addresses and bank accounts, each
  # of which has one default. They are listed on the profile's page, so they
  # have no index of their own.
  resource :business_profile, only: [ :show, :edit, :update ] do
    # 現金を管理する: whether 現金 is offered as 支払元 and 入金先.
    patch :cash
  end
  resources :business_addresses, path: "business_profile/addresses", except: [ :index, :show ] do
    post :make_default, on: :member
  end
  resources :bank_accounts, path: "business_profile/bank_accounts", except: [ :index, :show ] do
    post :make_default, on: :member
  end

  # 請求書・領収書 and the clients they go to span years too.
  resources :clients, except: :show
  resources :documents do
    # The form's live preview: form params in, PDF out, nothing saved.
    post :preview, on: :collection
    member do
      post :issue
      post :void
      post :register_revenue
      get :pdf
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
