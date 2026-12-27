-- client photos: only a name the server just handed out can be uploaded, and nobody can list the bucket
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('photos','photos',true,3145728,array['image/jpeg']);
create policy "photo upload" on storage.objects for insert to anon with check (bucket_id='photos' and app.photo_new(name));
create policy "photo removal reads" on storage.objects for select to anon using (bucket_id='photos' and app.photo_gone(name));
create policy "photo removal" on storage.objects for delete to anon using (bucket_id='photos' and app.photo_gone(name));
