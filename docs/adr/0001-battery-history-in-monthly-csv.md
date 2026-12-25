# Battery history in monthly CSV files

The battery plugin saves one sample a minute and keeps them forever, so the format had to be easy to write and small. We use one CSV file per month and gzip finished months, over SQLite: a simulated year took about 4 MB against 13.5 MB. The columns are now fixed by the saved history, so changing them means converting old files.
