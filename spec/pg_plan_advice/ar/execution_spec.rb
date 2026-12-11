RSpec.describe PgPlanAdvice::AR::Execution do
  let(:sql) { [] }

  around do |example|
    on_unsupported = PgPlanAdvice.on_unsupported
    example.run
  ensure
    PgPlanAdvice.on_unsupported = on_unsupported
  end

  def connection(database_version: 190_000, module_loaded: true, transaction_open: false, current_advice: nil)
    conn = ActiveRecord::ConnectionAdapters::PostgreSQLAdapter.allocate
    allow(conn).to receive_messages(database_version:, transaction_open?: transaction_open, inspect: "#<connection>")
    allow(conn).to receive(:quote) { |value| value.nil? ? "NULL" : "'#{value}'" }
    allow(conn).to receive(:transaction).and_yield
    stub_queries(conn, module_loaded:, current_advice:)
    conn
  end

  def stub_queries(conn, module_loaded:, current_advice:)
    allow(conn).to receive(:select_value) do |query|
      sql << query
      if query.include?("pg_settings") then (1 if module_loaded)
      elsif query.include?("current_setting") then current_advice
      end
    end
  end

  def run(conn, advice = "SEQ_SCAN(a)", &block)
    described_class.with_advice(conn, advice, &block || -> { :result })
  end

  def advice_query(value) = "SELECT set_config('pg_plan_advice.advice', #{value}, true)"

  describe ".with_advice" do
    it "applies the advice in a new transaction" do
      conn = connection

      expect(run(conn)).to eq(:result)
      expect(conn).to have_received(:transaction)
      expect(sql.grep(/set_config/)).to eq([advice_query("'SEQ_SCAN(a)'")])
    end

    it "applies the advice before running the query" do
      conn = connection

      run(conn) { expect(sql.grep(/set_config/).size).to eq(1) }
    end

    it "restores the previous advice in an open transaction" do
      conn = connection(transaction_open: true, current_advice: "HASH_JOIN(b)")

      run(conn)

      expect(conn).not_to have_received(:transaction)
      expect(sql.grep(/set_config/)).to eq([advice_query("'SEQ_SCAN(a)'"), advice_query("'HASH_JOIN(b)'")])
    end

    it "restores the previous advice when it was never set" do
      run(connection(transaction_open: true, current_advice: nil))

      expect(sql.grep(/set_config/).last).to eq(advice_query("NULL"))
    end

    it "restores the previous advice when the query raises" do
      conn = connection(transaction_open: true, current_advice: "")

      expect { run(conn) { raise ArgumentError } }.to raise_error(ArgumentError)
      expect(sql.grep(/set_config/).last).to eq(advice_query("''"))
    end

    it "ignores errors while restoring the previous advice" do
      conn = connection(transaction_open: true, current_advice: "")
      allow(conn).to receive(:select_value).with(advice_query("''")).and_raise(ActiveRecord::StatementInvalid)

      expect(run(conn)).to eq(:result)
      expect(conn).to have_received(:select_value).with(advice_query("''"))
    end

    it "runs the query without advice when advice is empty or nil" do
      conn = connection

      expect(run(conn, "")).to eq(:result)
      expect(run(conn, nil)).to eq(:result)
      expect(sql).to be_empty
    end
  end

  describe "support check" do
    it "accepts PostgreSQL 19 and newer" do
      expect(run(connection)).to eq(:result)
      expect(run(connection(database_version: 200_001))).to eq(:result)
    end

    context "when on_unsupported is :raise" do
      it "raises on other adapters" do
        conn = ActiveRecord::ConnectionAdapters::AbstractAdapter.allocate

        expect { run(conn) }
          .to raise_error(PgPlanAdvice::UnsupportedDatabaseError, "pg_plan_advice requires PostgreSQL, got: Abstract")
      end

      it "raises on PostgreSQL older than 19" do
        expect { run(connection(database_version: 180_004)) }
          .to raise_error(PgPlanAdvice::UnsupportedDatabaseError,
                          "pg_plan_advice requires PostgreSQL 19 or newer, got: 18.4")
      end

      it "raises when the module is not loaded" do
        expect { run(connection(module_loaded: false)) }
          .to raise_error(PgPlanAdvice::UnsupportedDatabaseError,
                          "pg_plan_advice module is not loaded, load it with shared_preload_libraries")
      end

      it "raises on every query, not only the first one" do
        conn = connection(module_loaded: false)

        2.times { expect { run(conn) }.to raise_error(PgPlanAdvice::UnsupportedDatabaseError) }
      end
    end

    context "when on_unsupported is :warn" do
      let(:logger) { instance_double(Logger, warn: nil) }

      before do
        PgPlanAdvice.on_unsupported = :warn
        allow(ActiveRecord::Base).to receive(:logger).and_return(logger)
      end

      it "logs a warning and runs the query without advice" do
        expect(run(connection(database_version: 180_004))).to eq(:result)
        expect(sql.grep(/set_config/)).to be_empty
        expect(logger).to have_received(:warn).with(
          "pg_plan_advice requires PostgreSQL 19 or newer, got: 18.4, running queries without advice"
        )
      end

      it "logs once per connection" do
        conn = connection(database_version: 180_004)

        2.times { run(conn) }

        expect(logger).to have_received(:warn).once
      end

      it "works without a logger" do
        allow(ActiveRecord::Base).to receive(:logger).and_return(nil)

        expect(run(connection(database_version: 180_004))).to eq(:result)
      end
    end

    context "when on_unsupported is :ignore" do
      it "runs the query without advice" do
        PgPlanAdvice.on_unsupported = :ignore

        expect(run(connection(module_loaded: false))).to eq(:result)
        expect(sql.grep(/set_config/)).to be_empty
      end
    end

    describe "cache" do
      it "checks a supported connection once" do
        conn = connection

        2.times { run(conn) }

        expect(sql.grep(/pg_settings/).size).to eq(1)
      end

      it "checks an unsupported connection once" do
        PgPlanAdvice.on_unsupported = :ignore
        conn = connection(module_loaded: false)

        2.times { run(conn) }

        expect(sql.grep(/pg_settings/).size).to eq(1)
      end

      it "checks each connection separately" do
        expect(run(connection)).to eq(:result)
        expect { run(connection(module_loaded: false)) }.to raise_error(PgPlanAdvice::UnsupportedDatabaseError)
      end
    end
  end
end
