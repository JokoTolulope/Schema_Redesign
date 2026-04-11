# Schema Redesign
### Normalizing an existing production-style schema through incremental table alterations, constraint enforcement, and structural improvements

---

## Project Overview

This project completes a three-part series:

| Repository | What It Did |
|---|---|
| [Product Database Audit System](https://github.com/JokoTolulope/Product_Database_Audit) | Found the problems — identified 6 categories of data quality issues in the original schema |
| [Data Integrity on Product Table](https://github.com/JokoTolulope/Data-Integrity-on-product-table) | Fixed the data — enforced constraints and built automated price audit logging |
| **Schema Redesign (this project)** | Rebuilt the foundation — normalized the existing schema through structured alterations |

The original schema was intentionally kept simple to focus on the audit layer. This project addresses every structural limitation documented in that project's "Known Design Limitations" section.

**Important:** Rather than dropping and rebuilding from scratch, this redesign alters the existing tables incrementally — the same approach used in real production environments where you cannot afford to lose existing data or take a system offline.

**Tools Used:** Microsoft SQL Server (MSSQL) · SSMS · T-SQL

---

## The Original Schema

```sql
suppliers (supplier_id, supplier_name, country, contact_email)

products  (product_id, product_name, category, price,
           stock_quantity, supplier_id, created_at)

orders    (order_id, product_id, customer_id,
           quantity, order_date, status)
```

Three tables. Functional but with structural problems that compound at scale.

---

## Problems Identified and How Each Was Fixed

### Problem 1 — Order Status Stored as Free Text

**Original design:**
```sql
orders (..., status VARCHAR(20))
-- Any value accepted -- 'Completed', 'completed', 'done', 'DONE' all valid
```

The status column was a plain VARCHAR with no constraint on what values could be entered. This enabled inconsistent data and was directly linked to the business logic violation found in the audit project — 116 completed orders with no quantity recorded.

**Fix — Created an order_status lookup table:**
```sql
CREATE TABLE Order_Status (
    order_status_id INT IDENTITY(1,1) PRIMARY KEY,
    order_status    VARCHAR(50) NOT NULL UNIQUE
)

INSERT INTO Order_Status (order_status)
SELECT 'Pending'
UNION ALL SELECT 'Processing'
UNION ALL SELECT 'Completed'
UNION ALL SELECT 'Cancelled'
UNION ALL SELECT 'Returned'
```

Then altered orders to reference it:
```sql
ALTER TABLE orders
DROP COLUMN status

ALTER TABLE orders
ADD order_status_id INT
CONSTRAINT FK_orders_order_status
FOREIGN KEY (order_status_id) REFERENCES Order_Status(order_status_id)
```

**Why this matters:** An order can now only hold a status that exists in the Order_Status table. Adding new statuses is done by inserting into the lookup table — not by changing application code or hoping free text stays consistent.

---

### Problem 2 — Category Stored as Free Text

**Original design:**
```sql
products (..., category VARCHAR(50), ...)
-- Free text -- 'Electronics', 'Electroniks', 'gadgets' all accepted
```

Category was a plain text column on the products table. Nothing enforced consistency. Over time this produces grouping and reporting errors as the same category accumulates different spellings and variations.

**Fix — Created a categories lookup table and replaced the column:**
```sql
CREATE TABLE Categories (
    Category_id   INT IDENTITY(1,1) PRIMARY KEY,
    Category_name VARCHAR(100) NOT NULL UNIQUE
)

INSERT INTO Categories (Category_name)
SELECT 'Electronics'
UNION ALL SELECT 'Clothing'
UNION ALL SELECT 'Food'
UNION ALL SELECT 'Furniture'
UNION ALL SELECT 'Beauty'
UNION ALL SELECT 'Sports'
```

Then altered products to replace free text with a foreign key reference:
```sql
ALTER TABLE products
DROP COLUMN category

ALTER TABLE products
ADD Category_id INT,
CONSTRAINT fk_products_Categories
FOREIGN KEY (Category_id) REFERENCES Categories(Category_id)
```

**Why this matters:** Products can now only be assigned categories that exist in the Categories table. Category reporting becomes reliable because the values are always consistent and controlled.

---

### Problem 3 — No Foreign Key on supplier_id in Products

**Original design:**
```sql
products (..., supplier_id INT, ...)
-- supplier_id had no foreign key constraint
-- A product could reference a supplier that did not exist
```

The products table stored supplier_id but had no enforcement that the supplier actually existed in the suppliers table. This is the same class of problem that caused 100% orphaned orders in the audit project.

**Fix — Added foreign key constraint and created_at column to suppliers:**
```sql
ALTER TABLE products
ADD CONSTRAINT fk_products_suppliers
FOREIGN KEY (supplier_id) REFERENCES suppliers(supplier_id)

ALTER TABLE suppliers
ADD created_at DATETIME DEFAULT GETDATE()
```

**Why this matters:** The database now rejects any product insert or update that references a non-existent supplier. Referential integrity is enforced at the database level — not dependent on application-level validation that can fail.

---

### Problem 4 — No Customers Table

**Original design:**
```sql
orders (..., customer_id INT, ...)
-- customer_id referenced nothing
-- No customer information could be stored or validated
```

`customer_id` in the orders table was a plain integer with no corresponding table. There was no way to validate that a customer existed before an order was created, store customer information, or build any customer analytics.

**Fix — Created a dedicated customers table:**
```sql
CREATE TABLE Customers (
    Customer_id  INT IDENTITY(1,1) PRIMARY KEY,
    First_name   VARCHAR(100) NOT NULL,
    Last_name    VARCHAR(100) NOT NULL,
    Email        VARCHAR(150) UNIQUE,
    Phone_Number VARCHAR(20),
    Region       VARCHAR(100),
    Is_Active    INT DEFAULT 1,
    Created_at   DATETIME DEFAULT GETDATE()
)
```

Then enforced the relationship on orders:
```sql
ALTER TABLE orders
ADD CONSTRAINT FK_orders_customers
FOREIGN KEY (customer_id) REFERENCES Customers(Customer_id)
```

**Note on existing data:** Before applying the foreign key, existing order records were checked to identify any customer_id values that did not exist in the new customers table:

```sql
SELECT DISTINCT o.Customer_id
FROM orders o
LEFT JOIN Customers c ON o.Customer_id = c.Customer_id
WHERE c.Customer_id IS NULL
```

This is a critical step in any production schema migration — applying a foreign key to a table with existing data requires verifying the data is clean first. The same principle was applied in the Data Integrity project when enforcing the unique constraint on products.

**Why this matters:** Every order now must belong to a real, identifiable customer. Customer analytics, segmentation, and retention reporting all become possible with a properly structured customers table.

---

### Problem 5 — One Order Could Only Contain One Product

**Original design:**
```sql
orders (order_id, product_id, customer_id, quantity, order_date, status)
-- product_id and quantity sat directly on the orders table
-- One order = one product only
```

Placing `product_id` and `quantity` directly on the orders table meant a single order could only ever reference one product. In any real retail system a customer places one order with multiple items. This design made multi-product orders structurally impossible.

**Fix — Moved product and quantity to a dedicated order_items table:**

First, the columns were removed from orders and a Total_amount column was added to store the calculated order total:
```sql
ALTER TABLE orders
DROP COLUMN product_id, quantity

ALTER TABLE orders
ADD Total_amount DECIMAL(10,2)
```

Then the order_items table was created:
```sql
CREATE TABLE Order_items (
    Order_item_id INT IDENTITY(1,1) PRIMARY KEY,
    Order_id      INT NOT NULL,
    Product_id    INT NOT NULL,
    Quantity      INT NOT NULL CHECK (Quantity > 0),
    Unit_price    DECIMAL(10,2) NOT NULL CHECK (Unit_price > 0),
    FOREIGN KEY (Order_id)   REFERENCES orders(order_id),
    FOREIGN KEY (Product_id) REFERENCES products(product_id)
)
```

**Why `Unit_price` on order_items matters:**
Product prices change over time — this was the core problem addressed in the Data Integrity project. If order_items only stored product_id and looked up the price at report time, historical revenue figures would change every time a product price was updated. Storing `Unit_price` at the point of purchase locks in the exact price the customer paid — permanently protecting historical revenue accuracy.

**Why this matters:** The order header and order items pattern is the standard design for any transactional system. Revenue reporting, basket analysis, and order fulfilment all require this separation to work correctly.

---

### Problem 6 — No Data Validation Constraints

**Original design:** No CHECK constraints preventing invalid data from entering the system.

**Fix — Added validation constraints:**
```sql
-- Stock quantity cannot go negative
ALTER TABLE products
ADD CONSTRAINT Check_quantity_positive
CHECK (stock_quantity >= 0)

-- Order item quantity must be greater than zero
Quantity INT NOT NULL CHECK (Quantity > 0)

-- Unit price must be greater than zero
Unit_price DECIMAL(10,2) NOT NULL CHECK (Unit_price > 0)
```

Also added `Is_Active INT DEFAULT 1` to both products and customers — a visibility flag that controls whether a record is active in the system, independent of any other column value.

**Why this matters:** CHECK constraints enforce business rules at the database level, independent of application code. Any insert or update that violates these rules is rejected automatically — regardless of where it originates.

---

## The Redesigned Schema

```sql
Order_Status  (order_status_id, order_status)

Categories    (Category_id, Category_name)

Suppliers     (supplier_id, supplier_name, country,
               contact_email, created_at)

Customers     (Customer_id, First_name, Last_name,
               Email, Phone_Number, Region,
               Is_Active, Created_at)

Products      (product_id, product_name, Category_id,
               price, stock_quantity, supplier_id,
               Is_Active, created_at)

Orders        (order_id, customer_id, order_date,
               order_status_id, Total_amount)

Order_items   (Order_item_id, Order_id, Product_id,
               Quantity, Unit_price)
```

---

## Entity Relationship Summary

```
Order_Status  <── Orders ──> Customers
                    │
                    ▼
              Order_items ──> Products ──> Suppliers
                                  │
                                  └──> Categories
```

Every relationship is enforced with a foreign key constraint. No table can contain a reference to a record that does not exist in its parent table.

---

## Design Decisions Summary

| Decision | Reason |
|---|---|
| Altered existing tables rather than rebuilding | Reflects real production practice — data is preserved, changes are incremental |
| Added Customers table | Resolves dangling customer_id — enforces referential integrity on orders |
| Added Categories lookup table | Replaces free text category — enforces consistent values across all products |
| Added Order_Status lookup table | Replaces free VARCHAR status — enforces only valid status values |
| Added Order_items table | Separates order header from line items — enables multi-product orders |
| Added Unit_price on Order_items | Locks purchase price at transaction time — protects historical revenue accuracy |
| Added Is_Active on Products and Customers | Proper visibility control — independent of other column values |
| Enforced all foreign keys | Prevents orphaned records — the root cause of 100% orphaned orders in the audit project |
| Added CHECK constraints throughout | Enforces business rules at database level — independent of application logic |
| Checked existing data before applying FK on orders | Production-safe migration practice — foreign keys cannot be applied to dirty data |

---

## Normalization Assessment

| Normal Form | Status | Evidence |
|---|---|---|
| 1NF | Achieved | All columns are atomic, no repeating groups |
| 2NF | Achieved | All non-key columns depend on the full primary key |
| 3NF | Achieved | No transitive dependencies — category and status extracted to lookup tables |

---

## How To Run This Project

> **Note:** This script alters existing tables from the Product Database Audit System. Run the audit project schema and data generation scripts first before running this redesign.

1. Complete the [Product Database Audit System](https://github.com/JokoTolulope/Product_Database_Audit) setup first
2. Run `Schema_Redesign.sql` — creates lookup tables, alters existing tables, adds constraints, and creates order_items
3. Review the verification queries at the end to confirm all tables, foreign keys, and constraints are in place

---

## Repository Structure

```
schema-redesign/
│
├── README.md            -- This file
└── Schema_Redesign.sql  -- Full schema redesign script
```

---

## Related Projects

- [Product Database Audit System](https://github.com/JokoTolulope/Product_Database_Audit) — where the original schema was built and audited
- [Data Integrity on Product Table](https://github.com/JokoTolulope/Data-Integrity-on-product-table) — where constraints and price logging were first implemented

---
