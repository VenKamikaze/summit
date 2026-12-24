# Getting started: a small shop application

This tutorial builds an application with customers and their orders, from nothing to running. It takes about half an hour, and you need to know a little
SQL. Names in **bold** are buttons, links and labels on the screen.

You need a running Summit: see [Quick start](../README.md#quick-start). Open http://localhost:8080/, which shows the Summit IDE with the list of
applications.

<!-- testing/browser/b_091_getting_started.js follows these steps, and takes its input from the sql and js blocks in this file, in order.
     Change the two together. -->

## 1. Create the tables

Summit applications work on ordinary tables. Connect to Summit's database with `psql -h localhost -U summit summit` (the password is `summit_dev`,
unless you changed it), and run:

```sql
create table shop_customer (
  id    bigint generated always as identity primary key,
  name  varchar(100) not null unique,
  email varchar(200)
);
create table shop_order (
  id          bigint generated always as identity primary key,
  customer_id bigint not null references shop_customer,
  ordered_on  date not null default current_date,
  amount      numeric(10,2) not null,
  shipped     boolean not null default false
);
```

A table needs a primary key of one column to get a form. The rest of the definition matters too: Summit makes required fields, defaults, drop-downs
and checks from it.

## 2. Create the application

1. Click **Create Application**, enter the **Application Name** `Shop`, and click **Create and Choose a Table**.
2. Choose the **Table** `shop_customer`, enter the **Page Name** `Customers`, and click **Generate**.
3. Click **Add Another Table**. Choose `shop_order`, enter the page name `Orders`, and click **Generate**.
4. Click **Run Report**.

This is your application, with a menu, two reports and two forms. Try it:

1. Click **Customers** in the menu, then **Create**. Enter the **Name** `Ada` and click **Save**. Add `Grace` in the same way.
2. Click **Orders**, then **Create**. Choose the **Customer** `Ada`, enter the **Amount** `25`, and click **Save**.
3. Add an order for `Grace` with the amount `7`.

![The order form, with the developer toolbar below it](images/shop-order-form.png)

The dark bar at the bottom is only there for developers. It leads from the page that you are looking at to where it is edited.

## 3. Change a label

1. Open a customer: click **Customers** in the menu, then the row of `Ada`.
2. In the bar at the bottom, click **Edit region**, then **Customers**. A region is a part of a page, here the form.
3. Click **Fields**, then the row `email`.
4. Change the **Label** to `E-mail address` and click **Update**.

The path at the top of the page shows where you are: click **Customers - Create / Edit** in it to see everything the page consists of. **Run page**
opens the page in a new tab, with the new label.

## 4. Add a validation

An order now accepts the amount `-1`. To refuse that:

1. In the application, open the order of `Ada`, and click **Edit page** in the bar at the bottom.
2. Under **Validations** you see the checks that Summit made from the table. Click **Create validation**.
3. Set **Input is accepted if** to `The query returns the text true`, and enter this **Query**:

   ```sql
   select 'true' where CAST(summit_clean_input('numeric', :amount) as NUMERIC) > 0
   ```

4. Enter the **Error message** `Amount must be more than 0.`
5. Enter `Save, Update` in **Run when button pressed**, so that an order can still be deleted.
6. Click **Save**.

`:amount` is what the user entered in the field `amount`. That is always text and can be anything, so the query cannot just convert it to a number:
`summit_clean_input` returns null for text that is not one.

Open the order again, enter `-1` as the amount and click **Update**: the message appears, and nothing is saved.

## 5. Add a report with a query of your own

This page shows the orders that still have to be shipped, for all customers or one of them.

1. In the bar at the bottom of any page of the application, click **New page**. Enter the **Page Name** `Open Orders` and the **Page Number** `5`, and
   click **Save**.
2. Click **Create region**. Enter the **Region Name** `Open Orders` and this **Region Source (SQL)**, and click **Save**:

   ```sql
   select c.name as "Customer", o.ordered_on as "Ordered On", o.amount as "Amount"
     from shop_order o
     join shop_customer c on c.id = o.customer_id
    where not o.shipped
      and (coalesce(:customer_id, '') = '' or CAST(o.customer_id as VARCHAR) = :customer_id)
    order by o.ordered_on
   ```

`:customer_id` is the value of a field of that name in the same region, which does not exist yet. Add it:

1. Click **Fields**, then **Create**.
2. Enter the **Field Name** `customer_id` and the **Label** `Customer`.
3. Set **Field Type** to `Drop-Down Field` and **Field Template** to `Input Item - DropDown`.
4. Set **Options or Value From** to `Query of several rows (drop-down options)`, enter this **Options or Value Source**, and click **Save**:

   ```sql
   select '' as id, 'All customers' as name
   union all
   select CAST(id as VARCHAR), name from shop_customer
   ```

The last part is a button that opens the page again with the chosen customer in its address, from where the field gets its value:

1. Click **Fields** in the path at the top, then **Create**.
2. Enter the **Field Name** `Filter`. The name of a button is also its text.
3. Set **Field Type** to `Submit Button` and **Field Template** to `Input Item - Javascript Button`.
4. Set **Default Value From** to `Fixed text`, enter this **Default Value Source**, and click **Save**:

   ```js
   location.href = '?customer_id=' + document.querySelector('[name=customer_id]').value;
   ```

Click the first **Open Orders** in the path at the top, then **Run page**. Choose `Grace` and click **Filter**: only Grace's order is left.

![The open orders of one customer](images/shop-open-orders.png)

## 6. Put it in the menu

Without a menu of its own, an application lists the pages that need no parameters. This page has one, so it is missing. The first entry that you create
replaces that list, so add the other pages as well:

1. In the bar at the bottom, click **Application**, then **Shop** in the path at the top, then **Navigation**.
2. Click **Create entry**. Enter the **Text** `Customers`, set **Opens page** to `Customers (1)`, and click **Save**.
3. Do the same for `Orders`, which opens `Orders (3)`, and `Open Orders`, which opens `Open Orders (5)`.

## 7. Show a button on a condition

A shipped order should not be deleted:

1. In the application, open the order of `Ada`. In the bar at the bottom, click **Edit region**, then **Orders**.
2. Click **Fields**, then the row `Delete`.
3. The button is shown if a query finds a row, here the order itself. Change the **Condition Query** to this, and click **Update**:

   ```sql
   select 1 from shop_order where CAST(id as VARCHAR) = :id and not shipped
   ```

Open the order again, set **Shipped** to `Yes` and click **Update**. When you open it once more, **Delete** is gone, and **Open Orders** no longer lists
the order.

This hides the button. For a rule that must hold whatever a browser sends, add a validation for `Delete` with the same query, which is accepted if
`The query finds a row`.

## 8. Make a backup

The application is in the same database as its data, so one command saves both:

```bash
pg_dump -h localhost -U summit -f shop-backup.sql summit
```

Restore it into an empty database with `psql -h localhost -U summit -v ON_ERROR_STOP=1 -f shop-backup.sql <database>`.

## Next

- Before others can reach your server, read [Publishing an application](../README.md#publishing-an-application). The IDE is open to everyone until you do.
- [The authoring guide](metadata-authoring-guide.md) explains the rules for queries and `:names`, and how to write pages as SQL files.
- To remove this example, delete its parts in the IDE, from the fields up, then `drop table shop_order, shop_customer;`.
