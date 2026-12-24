# Getting started: a small shop application

This tutorial builds an application with customers and their orders, from nothing to running. It takes about half an hour. The later chapters use a
little SQL. Names in **bold** are buttons, links and labels on the screen.

You need a running Summit: see [Quick start](../README.md#quick-start). Open http://localhost:8080/, which shows the Summit IDE with the list of
applications.

<!-- testing/browser/b_091_getting_started.js follows these steps, and takes its input from the text, csv, sql and js blocks in this file, in order.
     Change the two together. -->

## 1. Create the application and its first table

Summit applications work on ordinary database tables. If you have none yet, the IDE makes them.

1. Click **Create Application**, enter the **Application Name** `Shop`, and click **Create and Choose a Table**.
2. There is no table to choose yet: click **New Table**. Enter the **Table Name** `Shop Customer`, and describe its **Columns**, one per line:

   ```text
   name text(100) required unique
   email text
   ```

3. Click **Review**. The **Statement** is what Summit is going to run. It has a key `id` as well, which every table needs to get a form.
4. Click **Create Table**. You are back where you choose a table, and this one is chosen. Enter the **Page Name** `Customers`, and click **Generate**.
5. Click **Run Report**.

This is your application, with a report and a form. Click **Create**, enter the **Name** `Ada` and click **Save**. Then click **Customers** in the menu, and
add `Grace` in the same way.

The dark bar at the bottom is only there for developers. It leads from the page that you are looking at to where it is edited. Keep the application
open in its own tab, and open the links of the bar in a new one (Ctrl+click, or Cmd+click on a Mac): then you can edit in one tab, and reload the
other to see the result.

## 2. Make a table from a spreadsheet

The orders are in a spreadsheet so far.

1. In the bar at the bottom, click **Page from table**, then **From a Spreadsheet**.
2. Enter the **Table Name** `Shop Order`, and paste this as the **Data**. You can also copy cells in a spreadsheet and paste them, or choose a CSV file.

   ```csv
   Customer,Ordered On,Amount,Shipped
   Ada,2026-12-01,25.00,no
   Grace,2026-12-03,7.50,no
   ```

3. Click **Continue**. Summit proposes a type for each column. It cannot know that the customers are those of the other table, or what is required, so
   change the **Columns** to this:

   ```text
   Customer -> shop_customer required
   "Ordered On" date required default today
   Amount number(10,2) required
   Shipped yes/no required default no
   ```

   The first line makes each order refer to a row of `shop_customer`, which is looked up by its name. **Types and examples** shows what else is possible.
4. Click **Review**, then **Create Table**, which also loads the two orders.
5. Enter the **Page Name** `Orders`, click **Generate**, and then **Run Report**.

Click the order of `Ada`: the form has a drop-down for the customer, a date picker and a checkbox, all made from the types of the columns.

![The order form, with the developer toolbar below it](images/shop-order-form.png)

## 3. Change a label

1. Open a customer: click **Customers** in the menu, then the row of `Ada`.
2. In the bar at the bottom, click **Edit region**, then **Customers**. A region is a part of a page, here the form.
3. Click **Fields**, then the row `email`.
4. Change the **Label** to `E-mail address` and click **Update**.

The path at the top of the page shows where you are: click **Customers - Create / Edit** in it to see everything the page consists of. **Run page**
opens the page in a new tab, as for a new customer, with the new label.

The list of customers still says `Email`: a label belongs to a field of a form. The headings of a report are the column names in its query, which is the
**Region Source (SQL)** of the report's region.

## 4. Add a validation

An order now accepts the amount `-1`. To refuse that:

1. In the application, open the order of `Ada`, and click **Edit page** in the bar at the bottom.
2. Scroll down to **Validations**, below the regions and the processing. It lists the checks that Summit made from the table. Click
   **Create validation**.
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

1. In the bar at the bottom of any page of the application, click **New page**. Enter the **Page Name** `Open Orders`, and click **Save**. The
   **Page Number** is already the next free one, `5`.
2. Click **Create region**. Enter the **Region Name** `Open Orders` and this **Region Source (SQL)**, and click **Save**:

   ```sql
   select o.id as _id, c.name as "Customer", o.ordered_on as "Ordered On", o.amount as "Amount"
     from shop_order o
     join shop_customer c on c.id = o.customer
    where not o.shipped
      and (coalesce(:customer, '') = '' or CAST(o.customer as VARCHAR) = :customer)
    order by o.ordered_on, o.id
   ```

`_id` is the key of the row. It is not shown, but needed to open a row, see below.

`:customer` is the value of a field of that name in the same region, which does not exist yet. Add it:

1. Click **Fields**, then **Create**.
2. Enter the **Field Name** `customer` and the **Label** `Customer`.
3. Set **Item Type** to `Input Item - DropDown`.
4. Enter this **Options or Value Source**, and click **Save**:

   ```sql
   select '' as id, 'All customers' as name
   union all
   select CAST(id as VARCHAR), name from shop_customer
   ```

The empty first option matters. When the page opens, nothing is chosen, so `:customer` is null and the report shows all orders. The browser shows the
first option anyway: without the empty one that would be a customer, above the orders of everyone.

The last part is a button that opens the page again with the chosen customer in its address, from where the field gets its value:

1. Click **Fields** in the path at the top, then **Create**.
2. Enter the **Field Name** `Filter`. The name of a button is also its text.
3. Set **Item Type** to `Input Item - Javascript Button`. Such a button runs a script in the browser. The other kind, `Input Item - Basic Submit`, sends
   the input to the server, for the validations and processing of the page, as **Save** does.
4. Enter this **Default Value Source**, which is the script, and click **Save**:

   ```js
   location.href = '?customer=' + document.querySelector('[name=customer]').value;
   ```

Click the first **Open Orders** in the path at the top, then **Run page**. Choose `Grace` and click **Filter**: only Grace's order is left.

![The open orders of one customer](images/shop-open-orders.png)

Everything else comes with the report: click a heading to sort, search in all columns, or click **Download CSV** to open the rows in a spreadsheet.

To open an order with a click on its row, add one more field to the region, `order_link`, with the **Item Type** `Link table rows to URL - Hidden`. Its
**Default Value Source** is the address of the order form without the id at the end, such as `10?id=`. You find the number in the address of the form:
open an order, and take what is between the last `/` and `?`.

## 6. Put it in the menu

Without a menu of its own, an application lists the pages that need no parameters. This page has one, so it is missing. Make a menu that has it:

1. In the bar at the bottom, click **Application**, then **Shop** in the path at the top, then **Navigation**.
2. Click **Create entry**. Enter the **Text** `Open Orders`, and set **Opens page** to `Open Orders (5)`.
3. Leave **Keep the current menu** checked, which also makes entries of the pages that are in the menu now, and click **Save**.

Click an entry in the list to change its text or its place.

## 7. Show a button on a condition

A shipped order should not be deleted:

1. In the application, open the order of `Ada`. In the bar at the bottom, click **Edit region**, then **Orders**.
2. Click **Fields**, then the row `Delete`.
3. The button is shown if a query finds a row, here the order itself. Change the **Condition Query** to this, and click **Update**:

   ```sql
   select 1 from shop_order where CAST(id as VARCHAR) = :id and not shipped
   ```

Open the order again, check **Shipped** and click **Update**. When you open it once more, **Delete** is gone, and **Open Orders** no longer lists
the order.

This hides the button. For a rule that must hold whatever a browser sends, add a validation for `Delete` with the same query, which is accepted if
`The query finds a row`.

## 8. Try a change on a copy

Click **Application** in the bar at the bottom, then **Shop** in the path at the top. This is the page of the application itself.

Click **Copy**, enter the **Application Name** `Shop Test`, and click **Copy** again. Whatever you change in the copy, `Shop` stays as it is. Only the
pages are copied: both applications work on the same tables, so an order that you delete in one is gone in the other.

When you no longer need the copy, click **Delete with contents** on its page, enter its name to confirm, and click **Delete**. The tables and their
data are never deleted.

## 9. Make a backup, or move the application

The application is in the same database as its data, so one command saves both:

```bash
pg_dump -h localhost -U summit -f shop-backup.sql summit
```

Restore it into an empty database with `psql -h localhost -U summit -v ON_ERROR_STOP=1 -f shop-backup.sql <database>`.

To bring only the application to another Summit, for example from your computer to a server:

1. On the page of the application, click **Export**, then **Download**. The file has the pages, but not the tables or their data.
2. Create the tables in the other database, as in chapters 1 and 2: the names of the tables and columns have to be the same.
3. Open the IDE there, click **Import** below the list of applications, then **Load from file**, choose the file, and click **Import**.

## Next

- Before others can reach your server, read [Publishing an application](../README.md#publishing-an-application). The IDE is open to everyone until you do.
- Everyone who can reach the server can use the shop. To require a login, open the application in the IDE and choose **Users and access**.
- [The authoring guide](metadata-authoring-guide.md) explains the rules for queries and `:names`, and how to write pages as SQL files.
- To remove this example, delete the application as in chapter 8, then its tables with `drop table shop_order, shop_customer;`.
