defmodule Ecto.Adapters.ClickHouse.DDLTest do
  use ExUnit.Case, async: true

  alias Ecto.Adapters.ClickHouse.DDL
  alias Ecto.Adapters.ClickHouse.Migration
  alias Ecto.Migration.Table

  describe ":alias column DDL emission" do
    test "emits '<name> <type> ALIAS <expr>' with no Nullable(...) wrapping" do
      table = %Table{name: :assignments, options: "ENGINE = MergeTree ORDER BY id"}

      commands = [
        {:add, :id, :id, [primary_key: true]},
        {:add, :status, Migration.enum8(pending: 0, active: 1, expired: 2),
         [alias: "multiIf(expired_at < now64(3), 'expired', 'active')"]}
      ]

      [sql] = DDL.execute_ddl({:create, table, commands})

      assert sql ==
               "CREATE TABLE \"assignments\" (\"id\" UInt64, \"status\" Enum8('pending' = 0, " <>
                 "'active' = 1, 'expired' = 2) ALIAS multiIf(expired_at < now64(3), 'expired', " <>
                 "'active')) ENGINE = MergeTree ORDER BY id"
    end

    test "skips the Nullable(...) wrapping even when :null is not given (the implicit default)" do
      table = %Table{name: :assignments, options: "ENGINE = MergeTree ORDER BY id"}

      commands = [
        {:add, :status, :string, [alias: "'active'"]}
      ]

      [sql] = DDL.execute_ddl({:create, table, commands})

      assert sql ==
               "CREATE TABLE \"assignments\" (\"status\" String ALIAS 'active') " <>
                 "ENGINE = MergeTree ORDER BY id"
    end

    test "skips the Nullable(...) wrapping when null: false is explicitly given" do
      table = %Table{name: :assignments, options: "ENGINE = MergeTree ORDER BY id"}

      commands = [
        {:add, :status, :string, [alias: "'active'", null: false]}
      ]

      [sql] = DDL.execute_ddl({:create, table, commands})

      assert sql ==
               "CREATE TABLE \"assignments\" (\"status\" String ALIAS 'active') " <>
                 "ENGINE = MergeTree ORDER BY id"
    end

    test "raises ArgumentError when :alias is combined with :default" do
      table = %Table{name: :assignments, options: "ENGINE = MergeTree ORDER BY id"}

      commands = [
        {:add, :status, :string, [alias: "'active'", default: "'pending'"]}
      ]

      assert_raise ArgumentError, ~r/can't combine :alias with :default/, fn ->
        DDL.execute_ddl({:create, table, commands})
      end
    end

    test "raises ArgumentError when :alias is combined with an explicit null: true" do
      table = %Table{name: :assignments, options: "ENGINE = MergeTree ORDER BY id"}

      commands = [
        {:add, :status, :string, [alias: "'active'", null: true]}
      ]

      assert_raise ArgumentError, ~r/can't combine :alias with null: true/, fn ->
        DDL.execute_ddl({:create, table, commands})
      end
    end

    test "raises ArgumentError when the :alias expression isn't a string" do
      table = %Table{name: :assignments, options: "ENGINE = MergeTree ORDER BY id"}

      commands = [
        {:add, :status, :string, [alias: :not_a_string]}
      ]

      assert_raise ArgumentError, ~r/must be a raw SQL expression string/, fn ->
        DDL.execute_ddl({:create, table, commands})
      end
    end
  end

  describe "generated: \"ALIAS <expr>\" column DDL emission" do
    @table %Table{name: :assignments, options: "ENGINE = MergeTree ORDER BY id"}

    test "emits '<name> <type> ALIAS <expr>' with no Nullable(...) wrapping" do
      commands = [
        {:add, :id, :id, [primary_key: true]},
        {:add, :status, Migration.enum8(pending: 0, active: 1, expired: 2),
         [generated: "ALIAS multiIf(expired_at < now64(3), 'expired', 'active')"]}
      ]

      [sql] = DDL.execute_ddl({:create, @table, commands})

      assert sql ==
               "CREATE TABLE \"assignments\" (\"id\" UInt64, \"status\" Enum8('pending' = 0, " <>
                 "'active' = 1, 'expired' = 2) ALIAS multiIf(expired_at < now64(3), 'expired', " <>
                 "'active')) ENGINE = MergeTree ORDER BY id"
    end

    test "accepts a lowercase keyword and surrounding whitespace, as heredocs produce" do
      commands = [{:add, :status, :string, [generated: "\n  alias\n  'active'\n"]}]

      [sql] = DDL.execute_ddl({:create, @table, commands})

      assert sql ==
               "CREATE TABLE \"assignments\" (\"status\" String ALIAS 'active') " <>
                 "ENGINE = MergeTree ORDER BY id"
    end

    test "raises ArgumentError for a generated value that isn't an ALIAS expression" do
      for generated <- ["ALWAYS AS (x + 1) STORED", "MATERIALIZED x + 1", "ALIAS", "ALIASx"] do
        commands = [{:add, :status, :string, [generated: generated]}]

        assert_raise ArgumentError, ~r/:generated .* must be "ALIAS <expression>"/s, fn ->
          DDL.execute_ddl({:create, @table, commands})
        end
      end
    end

    test "raises ArgumentError when the generated value isn't a string" do
      commands = [{:add, :status, :string, [generated: :not_a_string]}]

      assert_raise ArgumentError, ~r/:generated .* must be "ALIAS <expression>"/s, fn ->
        DDL.execute_ddl({:create, @table, commands})
      end
    end

    test "raises ArgumentError when combined with :alias" do
      commands = [{:add, :status, :string, [generated: "ALIAS 'a'", alias: "'b'"]}]

      assert_raise ArgumentError, ~r/can't combine :alias with :generated/, fn ->
        DDL.execute_ddl({:create, @table, commands})
      end
    end

    test "raises ArgumentError when combined with :default" do
      commands = [{:add, :status, :string, [generated: "ALIAS 'a'", default: "'b'"]}]

      assert_raise ArgumentError, ~r/can't combine :generated with :default/, fn ->
        DDL.execute_ddl({:create, @table, commands})
      end
    end

    test "raises ArgumentError when combined with an explicit null: true" do
      commands = [{:add, :status, :string, [generated: "ALIAS 'a'", null: true]}]

      assert_raise ArgumentError, ~r/can't combine :generated with null: true/, fn ->
        DDL.execute_ddl({:create, @table, commands})
      end
    end
  end

  describe "default engine" do
    @columns [{:add, :version, :bigint, [primary_key: true]}]

    test "is MergeTree when the table sets no engine or options" do
      table = %Table{name: :schema_migrations}

      assert [sql] = DDL.execute_ddl({:create_if_not_exists, table, @columns})
      assert sql =~ ~s[ENGINE = MergeTree ORDER BY ("version")]
    end

    test "uses the table's :engine" do
      table = %Table{name: :schema_migrations, engine: "ReplicatedMergeTree"}

      assert [sql] = DDL.execute_ddl({:create_if_not_exists, table, @columns})
      assert sql =~ ~s[ENGINE = ReplicatedMergeTree ORDER BY ("version")]
    end

    test "puts the table's :engine in front of options that have no ENGINE" do
      table = %Table{name: :t, engine: "ReplicatedMergeTree", options: "ORDER BY id"}

      assert [sql] = DDL.execute_ddl({:create, table, @columns})
      assert sql =~ ~r/\) ENGINE = ReplicatedMergeTree ORDER BY id$/
    end

    test "rejects an :engine alongside options that already set ENGINE" do
      table = %Table{
        name: :t,
        engine: "ReplicatedMergeTree",
        options: "ENGINE = MergeTree ORDER BY id"
      }

      assert_raise ArgumentError, ~r/both :engine and an ENGINE in :options/, fn ->
        DDL.execute_ddl({:create, table, @columns})
      end
    end
  end
end
